/**
 * [INS] Tactical Checkpoint Bots
 *
 * IA tatica por cima da IA nativa dos bots de Insurgency (2014) no modo
 * Checkpoint (coop). Os bots insurgentes (time 3) passam a:
 *
 *   - escolher posicoes de cobertura ao redor do objetivo ativo (anchors perto
 *     do ponto, overwatch mais longe cobrindo as rotas de aproximacao);
 *   - ir ate la por um pathfinding proprio (grid + A*), ja que o SourceMod nao
 *     expoe o nav mesh do jogo;
 *   - segurar posicao agachados/atras da cobertura e varrer as "lanes" abertas
 *     com a mira (pre-aim) em vez de olhar para o nada;
 *   - reagir a tiros e a callouts de aliados mirando antecipadamente no ponto
 *     de contato (e na direcao em que o inimigo estava indo);
 *   - contestar o ponto quando os jogadores comecam a captura;
 *   - devolver o controle para a IA nativa em combate proximo, travamento ou
 *     contra-ataque.
 *
 * Dependencias: apenas includes oficiais do SourceMod (sourcemod, sdktools).
 * NAO depende de insurgency.smx / insurgency.inc da comunidade; o estado do
 * jogo e lido direto das netprops (CINSObjectiveResource) e do GameRules.
 *
 * Requer SourceMod 1.11+ (sintaxe transicional/moderna, enum struct).
 */

#pragma semicolon 1
#pragma newdecls required
#pragma dynamic 32768

#include <sourcemod>
#include <sdktools>

#define PLUGIN_VERSION      "0.1.0"

// Times do Insurgency (2014): 2 = Security, 3 = Insurgents.
#define TEAM_SECURITY       2
#define TEAM_INSURGENTS     3

// ---------------------------------------------------------------------------
// Limites e parametros fixos
// ---------------------------------------------------------------------------
#define MAX_GRID_DIM        65
#define MAX_CELLS           (MAX_GRID_DIM * MAX_GRID_DIM)
#define MAX_SPOTS           32
#define MAX_ANCHOR_SPOTS    14
#define MAX_OVERWATCH_SPOTS 14
#define MAX_PATH_LEN        160
#define MAX_LANES           3
#define MAX_THREATS         5
#define MAX_CP              16

#define LANE_RAYS           24
#define LANE_RAY_LEN        2500.0
#define LANE_MIN_LEN        450.0

#define SPOT_MIN_DIST       150.0
#define ANCHOR_MAX_DIST     650.0
#define SPOT_MAX_DIST       1400.0
#define SPOT_SEPARATION     160.0
#define THREAT_MAX_DIST     1500.0

#define STEP_LIFT           19.0   // alturas ate isso o bot sobe andando
#define MAX_SLOPE_DZ        40.0

// Estados do "cerebro" de cada bot
enum
{
	BS_NATIVE = 0,   // IA nativa no controle
	BS_MOVING,       // andando ate o spot
	BS_HOLDING,      // segurando o spot
	BS_CONTEST       // correndo para o ponto sob captura
};

enum
{
	ROLE_ANCHOR = 0,
	ROLE_OVERWATCH
};

// ---------------------------------------------------------------------------
// Estruturas
// ---------------------------------------------------------------------------
enum struct CoverSpot
{
	float pos[3];
	float lanes[MAX_LANES];   // yaws (graus) que o bot deve varrer
	int   laneCount;
	float score;
	int   role;
	bool  crouch;             // true = agachado fica escondido, em pe "espia"
	int   owner;              // client dono do spot (0 = livre)
	int   cell;
	float blockedUntil;
}

enum struct BotBrain
{
	int   state;
	int   spot;
	int   lastSpot;
	int   path[MAX_PATH_LEN];
	int   pathLen;
	int   pathPos;

	float nextThink;
	float nextStuckCheck;
	int   stuckCount;
	float lastPos[3];
	float moveTarget[3];

	float releaseUntil;       // pausa de controle (combate) mantendo o estado
	float nativeUntil;        // tempo minimo em BS_NATIVE antes de reatribuir
	float contestUntil;
	float nextContestTry;

	int   enemy;
	float enemySeen;
	float enemyPos[3];

	float alertPos[3];
	float alertUntil;
	float lastContact;

	int   laneIdx;
	float laneSwitch;
	float laneJitter;
	float holdSince;
	float repositionAt;

	float aimPitch;
	float aimYaw;
	bool  aimValid;
	float lastCmdTime;

	void Reset()
	{
		this.state          = BS_NATIVE;
		this.spot           = -1;
		this.lastSpot       = -1;
		this.pathLen        = 0;
		this.pathPos        = 0;
		this.nextThink      = 0.0;
		this.nextStuckCheck = 0.0;
		this.stuckCount     = 0;
		this.releaseUntil   = 0.0;
		this.nativeUntil    = 0.0;
		this.contestUntil   = 0.0;
		this.nextContestTry = 0.0;
		this.enemy          = 0;
		this.enemySeen      = 0.0;
		this.alertUntil     = 0.0;
		this.lastContact    = 0.0;
		this.laneIdx        = 0;
		this.laneSwitch     = 0.0;
		this.laneJitter     = 0.0;
		this.holdSince      = 0.0;
		this.repositionAt   = 0.0;
		this.aimPitch       = 0.0;
		this.aimYaw         = 0.0;
		this.aimValid       = false;
		this.lastCmdTime    = 0.0;
		for (int i = 0; i < 3; i++)
		{
			this.lastPos[i]    = 0.0;
			this.moveTarget[i] = 0.0;
			this.enemyPos[i]   = 0.0;
			this.alertPos[i]   = 0.0;
		}
	}
}

// ---------------------------------------------------------------------------
// Globais
// ---------------------------------------------------------------------------
ConVar g_cvEnable;
ConVar g_cvRadius;
ConVar g_cvStep;
ConVar g_cvAnchorRatio;
ConVar g_cvContest;
ConVar g_cvTurnRate;
ConVar g_cvMoveSpeed;
ConVar g_cvAimMethod;
ConVar g_cvDebug;

bool  g_bLate;
bool  g_bMapLoaded;
bool  g_bCheckpoint;
bool  g_bLive;
bool  g_bCounterAttack;
bool  g_bActive;
bool  g_bGridReady;
bool  g_bHaveThreat;

int   g_iActiveCP = -2;           // -2 = forcar rebuild
int   g_offActive   = -1;
int   g_offSecCount = -1;
int   g_offCPPos    = -1;

float g_vCP[3];
float g_vThreat[3];
float g_flEyeStand = 64.0;
float g_flEyeDuck  = 40.0;

// Grid de navegacao proprio
int   g_iGridDim;
int   g_iCPCell = -1;
float g_flGridX0;
float g_flGridY0;
float g_flStep = 100.0;
float g_GridZ[MAX_CELLS];
bool  g_GridOK[MAX_CELLS];
int   g_GridEdge[MAX_CELLS];

// Buffers do A*
float g_flG[MAX_CELLS];
float g_flF[MAX_CELLS];
int   g_iParent[MAX_CELLS];
bool  g_bOpen[MAX_CELLS];
bool  g_bClosed[MAX_CELLS];

// Buffers de candidatos a spot
int   g_CandCell[MAX_CELLS];
float g_CandScore[MAX_CELLS];
int   g_CandRole[MAX_CELLS];
bool  g_CandCrouch[MAX_CELLS];
bool  g_CandUsed[MAX_CELLS];
int   g_iCandCount;

CoverSpot g_Spots[MAX_SPOTS];
int       g_iSpotCount;

BotBrain  g_Bot[MAXPLAYERS + 1];

int g_DirDX[8] = {1, 1, 0, -1, -1, -1, 0, 1};
int g_DirDY[8] = {0, 1, 1, 1, 0, -1, -1, -1};

float g_vHullMins[3]   = {-16.0, -16.0, 0.0};
float g_vHullMaxs[3]   = {16.0, 16.0, 70.0};
float g_vMoveMaxs[3]   = {16.0, 16.0, 46.0};

public Plugin myinfo =
{
	name        = "[INS] Tactical Checkpoint Bots",
	author      = "Claude",
	description = "Cover, pre-aim and objective defense for Checkpoint bots",
	version     = PLUGIN_VERSION,
	url         = ""
};

// ===========================================================================
// Ciclo de vida
// ===========================================================================
public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
	g_bLate = late;
	return APLRes_Success;
}

public void OnPluginStart()
{
	CreateConVar("sm_ins_tacbots_version", PLUGIN_VERSION, "Plugin version", FCVAR_NOTIFY | FCVAR_DONTRECORD);
	g_cvEnable      = CreateConVar("sm_ins_tacbots_enable", "1", "Enable tactical bot AI (Checkpoint only).", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvRadius      = CreateConVar("sm_ins_tacbots_grid_radius", "1600", "Half-size (units) of the nav grid around the active objective.", _, true, 600.0, true, 3200.0);
	g_cvStep        = CreateConVar("sm_ins_tacbots_grid_step", "100", "Grid cell size in units (smaller = finer, slower to build).", _, true, 64.0, true, 200.0);
	g_cvAnchorRatio = CreateConVar("sm_ins_tacbots_anchor_ratio", "0.5", "Fraction of defenders that hold close to the objective (rest go overwatch).", _, true, 0.0, true, 1.0);
	g_cvContest     = CreateConVar("sm_ins_tacbots_contest", "2", "How many bots rush the objective while players are capturing it.", _, true, 0.0, true, 8.0);
	g_cvTurnRate    = CreateConVar("sm_ins_tacbots_turn_rate", "200", "Max view turn rate in degrees/second while the plugin owns the aim.", _, true, 30.0, true, 720.0);
	g_cvMoveSpeed   = CreateConVar("sm_ins_tacbots_move_speed", "250", "Forward/side command speed used when the plugin drives movement.", _, true, 50.0, true, 450.0);
	g_cvAimMethod   = CreateConVar("sm_ins_tacbots_aim_method", "0", "0 = write angles in OnPlayerRunCmd, 1 = also TeleportEntity angles (try if bots ignore 0).", _, true, 0.0, true, 1.0);
	g_cvDebug       = CreateConVar("sm_ins_tacbots_debug", "0", "Print debug info to the server console.", _, true, 0.0, true, 1.0);
	AutoExecConfig(true, "ins_tactical_bots");

	HookEvent("round_start",            Event_RoundStart,   EventHookMode_PostNoCopy);
	HookEvent("round_begin",            Event_RoundBegin,   EventHookMode_PostNoCopy);
	HookEvent("round_end",              Event_RoundEnd,     EventHookMode_PostNoCopy);
	HookEvent("controlpoint_captured",  Event_PointCaptured, EventHookMode_PostNoCopy);
	HookEvent("player_spawn",           Event_PlayerSpawn);
	HookEvent("player_death",           Event_PlayerDeath);
	HookEvent("weapon_fire",            Event_WeaponFire);

	RegAdminCmd("sm_tacbots_dump",    Cmd_Dump,    ADMFLAG_ROOT, "Print objective netprop offsets and the computed cover spots.");
	RegAdminCmd("sm_tacbots_rebuild", Cmd_Rebuild, ADMFLAG_ROOT, "Force rebuild of the nav grid and cover spots.");

	for (int i = 0; i <= MAXPLAYERS; i++)
	{
		g_Bot[i].Reset();
	}

	CacheOffsets();
	CreateTimer(1.0, Timer_Strategy, _, TIMER_REPEAT);

	if (g_bLate)
	{
		g_bMapLoaded = true;
		g_bLive      = true;
		UpdateGameMode();
	}
}

public void OnMapStart()
{
	g_bMapLoaded  = true;
	g_bLive       = false;
	g_bGridReady  = false;
	g_bHaveThreat = false;
	g_iActiveCP   = -2;
	g_iSpotCount  = 0;
	CacheOffsets();
	UpdateGameMode();
	for (int i = 0; i <= MAXPLAYERS; i++)
	{
		g_Bot[i].Reset();
	}
}

public void OnMapEnd()
{
	g_bMapLoaded = false;
	g_bLive      = false;
	g_bActive    = false;
}

public void OnClientDisconnect(int client)
{
	Brain_ReleaseSpot(client);
	g_Bot[client].Reset();
}

void CacheOffsets()
{
	g_offActive   = FindSendPropInfo("CINSObjectiveResource", "m_nActivePushPointIndex");
	g_offSecCount = FindSendPropInfo("CINSObjectiveResource", "m_nSecurityCount");
	g_offCPPos    = FindSendPropInfo("CINSObjectiveResource", "m_vCPPositions");
}

void UpdateGameMode()
{
	ConVar cv = FindConVar("mp_gamemode");
	if (cv == null)
	{
		g_bCheckpoint = false;
		return;
	}
	char mode[32];
	cv.GetString(mode, sizeof(mode));
	g_bCheckpoint = StrEqual(mode, "checkpoint", false);
}

// ===========================================================================
// Eventos
// ===========================================================================
public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	g_bLive     = false;
	g_iActiveCP = -2;
	UpdateGameMode();
	ReleaseAllBots();
}

public void Event_RoundBegin(Event event, const char[] name, bool dontBroadcast)
{
	g_bLive = true;
}

public void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
	g_bLive = false;
	ReleaseAllBots();
}

public void Event_PointCaptured(Event event, const char[] name, bool dontBroadcast)
{
	g_iActiveCP = -2;   // forca recalculo no proximo tick da estrategia
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client > 0)
	{
		Brain_ReleaseSpot(client);
		g_Bot[client].Reset();
	}
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client > 0)
	{
		Brain_ReleaseSpot(client);
		g_Bot[client].Reset();
	}
}

// Tiro de um jogador: bots por perto "ouvem" e miram na direcao do som.
public void Event_WeaponFire(Event event, const char[] name, bool dontBroadcast)
{
	if (!g_bActive)
	{
		return;
	}

	int shooter = GetClientOfUserId(event.GetInt("userid"));
	if (shooter <= 0 || !IsClientInGame(shooter) || GetClientTeam(shooter) != TEAM_SECURITY)
	{
		return;
	}

	float src[3];
	GetClientAbsOrigin(shooter, src);
	src[2] += 56.0;

	float now = GetGameTime();
	for (int b = 1; b <= MaxClients; b++)
	{
		if (!IsDefenderBot(b) || g_Bot[b].enemy > 0)
		{
			continue;
		}
		float bp[3];
		GetClientAbsOrigin(b, bp);
		if (GetVectorDistance(bp, src) > 2200.0)
		{
			continue;
		}
		CopyVec(src, g_Bot[b].alertPos);
		g_Bot[b].alertUntil  = now + 3.5;
		g_Bot[b].lastContact = now;
	}
}

// ===========================================================================
// Comandos de admin
// ===========================================================================
public Action Cmd_Dump(int client, int args)
{
	ReplyToCommand(client, "[TacBots] checkpoint=%d live=%d counter=%d activeCP=%d gridReady=%d spots=%d",
		g_bCheckpoint, g_bLive, g_bCounterAttack, g_iActiveCP, g_bGridReady, g_iSpotCount);
	ReplyToCommand(client, "[TacBots] offsets: m_nActivePushPointIndex=%d m_nSecurityCount=%d m_vCPPositions=%d (-1 = prop not found)",
		g_offActive, g_offSecCount, g_offCPPos);
	ReplyToCommand(client, "[TacBots] cp=(%.0f %.0f %.0f) eyeStand=%.1f eyeDuck=%.1f", g_vCP[0], g_vCP[1], g_vCP[2], g_flEyeStand, g_flEyeDuck);

	for (int s = 0; s < g_iSpotCount; s++)
	{
		char roleName[16];
		strcopy(roleName, sizeof(roleName), (g_Spots[s].role == ROLE_ANCHOR) ? "anchor" : "overwatch");
		ReplyToCommand(client, "  spot %d role=%s score=%.2f crouch=%d lanes=%d owner=%d pos=(%.0f %.0f %.0f)",
			s, roleName, g_Spots[s].score,
			g_Spots[s].crouch, g_Spots[s].laneCount, g_Spots[s].owner,
			g_Spots[s].pos[0], g_Spots[s].pos[1], g_Spots[s].pos[2]);
	}
	return Plugin_Handled;
}

public Action Cmd_Rebuild(int client, int args)
{
	g_iActiveCP = -2;
	ReplyToCommand(client, "[TacBots] Rebuild scheduled for the next strategy tick.");
	return Plugin_Handled;
}

// ===========================================================================
// Camada estrategica (1x por segundo)
// ===========================================================================
public Action Timer_Strategy(Handle timer)
{
	if (!g_cvEnable.BoolValue || !g_bMapLoaded || !g_bCheckpoint)
	{
		g_bActive = false;
		return Plugin_Continue;
	}

	g_bCounterAttack = view_as<bool>(GameRules_GetProp("m_bCounterAttack"));
	g_bActive        = g_bLive && !g_bCounterAttack;

	if (!g_bActive)
	{
		ReleaseAllBots();   // contra-ataque: IA nativa ataca normalmente
		return Plugin_Continue;
	}

	SampleEyeHeights();
	UpdateThreat();

	int cp = GetActivePoint();
	if (cp != g_iActiveCP)
	{
		RebuildWorld(cp);
	}

	if (!g_bGridReady || g_iSpotCount == 0)
	{
		return Plugin_Continue;
	}

	float now = GetGameTime();
	Strategy_Contest(now);
	Strategy_Assign(now);
	return Plugin_Continue;
}

void RebuildWorld(int cp)
{
	g_iActiveCP  = cp;
	g_bGridReady = false;
	g_iSpotCount = 0;
	ReleaseAllBots();

	if (cp < 0 || !GetCPPosition(cp, g_vCP))
	{
		DebugLog("RebuildWorld: no valid objective position (cp=%d)", cp);
		return;
	}

	float t0 = GetEngineTime();
	BuildGrid();
	BuildSpots();
	g_bGridReady = true;

	LogMessage("Objective %d at (%.0f %.0f %.0f): grid %dx%d, %d cover spots, built in %.0f ms",
		cp, g_vCP[0], g_vCP[1], g_vCP[2], g_iGridDim, g_iGridDim, g_iSpotCount, (GetEngineTime() - t0) * 1000.0);
}

// Mede a altura real dos olhos (em pe / agachado) em vez de chutar constantes.
void SampleEyeHeights()
{
	for (int c = 1; c <= MaxClients; c++)
	{
		if (!IsClientInGame(c) || !IsPlayerAlive(c))
		{
			continue;
		}
		int flags = GetEntityFlags(c);
		if (!(flags & FL_ONGROUND))
		{
			continue;
		}
		float org[3], eye[3];
		GetClientAbsOrigin(c, org);
		GetClientEyePosition(c, eye);
		float h = eye[2] - org[2];
		if (h < 20.0 || h > 100.0)
		{
			continue;
		}
		if (flags & FL_DUCKING)
		{
			g_flEyeDuck = h;
		}
		else
		{
			g_flEyeStand = h;
		}
	}
}

// Centroide dos jogadores humanos vivos perto do objetivo = de onde vem a ameaca.
void UpdateThreat()
{
	float sum[3];
	sum[0] = 0.0;
	sum[1] = 0.0;
	sum[2] = 0.0;
	int n = 0;
	for (int p = 1; p <= MaxClients; p++)
	{
		if (!IsClientInGame(p) || !IsPlayerAlive(p) || GetClientTeam(p) != TEAM_SECURITY)
		{
			continue;
		}
		float pos[3];
		GetClientAbsOrigin(p, pos);
		if (g_bGridReady && Dist2D(pos, g_vCP) > 3500.0)
		{
			continue;
		}
		sum[0] += pos[0];
		sum[1] += pos[1];
		sum[2] += pos[2];
		n++;
	}
	if (n > 0)
	{
		g_vThreat[0] = sum[0] / float(n);
		g_vThreat[1] = sum[1] / float(n);
		g_vThreat[2] = sum[2] / float(n);
		g_bHaveThreat = true;
	}
}

// Distribui spots aos bots livres (no maximo 2 por tick por causa do A*).
void Strategy_Assign(float now)
{
	int total   = 0;
	int anchors = 0;
	for (int c = 1; c <= MaxClients; c++)
	{
		if (!IsDefenderBot(c))
		{
			continue;
		}
		total++;
		int s = g_Bot[c].spot;
		if (s >= 0 && g_Spots[s].role == ROLE_ANCHOR)
		{
			anchors++;
		}
	}
	int wantAnchors = RoundToCeil(float(total) * g_cvAnchorRatio.FloatValue);

	int budget = 2;
	for (int c = 1; c <= MaxClients && budget > 0; c++)
	{
		if (!IsDefenderBot(c) || g_Bot[c].state != BS_NATIVE || now < g_Bot[c].nativeUntil)
		{
			continue;
		}

		// Bot ainda fora do grid (acabou de nascer, longe): a IA nativa traz ele ate perto.
		float botPos[3];
		GetClientAbsOrigin(c, botPos);
		if (NearestCell(botPos) < 0)
		{
			g_Bot[c].nativeUntil = now + 2.0;
			continue;
		}

		// Ja tem spot (ex.: voltou de um contest): so refaz o caminho.
		if (g_Bot[c].spot >= 0)
		{
			budget--;
			if (!Brain_StartPathToSpot(c, now))
			{
				g_Spots[g_Bot[c].spot].blockedUntil = now + 15.0;
				Brain_ReleaseSpot(c);
				g_Bot[c].nativeUntil = now + 4.0;
			}
			continue;
		}

		int want = (anchors < wantAnchors) ? ROLE_ANCHOR : ROLE_OVERWATCH;
		int pick = PickSpotFor(c, want, now);
		if (pick < 0)
		{
			continue;
		}

		budget--;
		g_Spots[pick].owner = c;
		g_Bot[c].spot       = pick;
		if (Brain_StartPathToSpot(c, now))
		{
			if (g_Spots[pick].role == ROLE_ANCHOR)
			{
				anchors++;
			}
			g_Bot[c].lastContact = now;
		}
		else
		{
			// fora do grid ou sem caminho: deixa a IA nativa trazer o bot ate perto
			g_Spots[pick].owner        = 0;
			g_Spots[pick].blockedUntil = now + 8.0;
			g_Bot[c].spot              = -1;
			g_Bot[c].nativeUntil       = now + 2.5;
		}
	}
}

int PickSpotFor(int client, int wantRole, float now)
{
	float pos[3];
	GetClientAbsOrigin(client, pos);

	int   best     = -1;
	float bestCost = 999999.0;
	for (int s = 0; s < g_iSpotCount; s++)
	{
		if (g_Spots[s].owner != 0 || now < g_Spots[s].blockedUntil || s == g_Bot[client].lastSpot)
		{
			continue;
		}
		float cost = GetVectorDistance(pos, g_Spots[s].pos) - g_Spots[s].score * 150.0;
		if (g_Spots[s].role != wantRole)
		{
			cost += 600.0;
		}
		if (cost < bestCost)
		{
			bestCost = cost;
			best     = s;
		}
	}
	return best;
}

// Jogadores na zona de captura: manda os bots mais proximos contestarem.
void Strategy_Contest(float now)
{
	int onPoint = GetSecurityOnPoint(g_iActiveCP);
	if (onPoint <= 0 || g_iCPCell < 0)
	{
		return;
	}

	int want = g_cvContest.IntValue;
	int have = 0;
	for (int c = 1; c <= MaxClients; c++)
	{
		if (IsDefenderBot(c) && g_Bot[c].state == BS_CONTEST)
		{
			have++;
		}
	}

	while (have < want)
	{
		int   best  = 0;
		float bestD = 1.0e9;
		for (int c = 1; c <= MaxClients; c++)
		{
			if (!IsDefenderBot(c) || now < g_Bot[c].nextContestTry)
			{
				continue;
			}
			if (g_Bot[c].state != BS_HOLDING && g_Bot[c].state != BS_MOVING)
			{
				continue;
			}
			float pos[3];
			GetClientAbsOrigin(c, pos);
			float d = Dist2D(pos, g_vCP);
			if (d < bestD)
			{
				bestD = d;
				best  = c;
			}
		}
		if (best == 0)
		{
			break;
		}
		g_Bot[best].nextContestTry = now + 6.0;
		if (Brain_StartContest(best, now))
		{
			have++;
		}
	}
}

// ===========================================================================
// Cerebro por bot
// ===========================================================================
bool IsDefenderBot(int client)
{
	return client > 0 && client <= MaxClients
		&& IsClientInGame(client)
		&& IsFakeClient(client)
		&& IsPlayerAlive(client)
		&& GetClientTeam(client) == TEAM_INSURGENTS;
}

void Brain_ReleaseSpot(int client)
{
	int s = g_Bot[client].spot;
	if (s >= 0 && s < g_iSpotCount && g_Spots[s].owner == client)
	{
		g_Spots[s].owner = 0;
	}
	g_Bot[client].spot = -1;
}

void ReleaseAllBots()
{
	for (int c = 1; c <= MaxClients; c++)
	{
		g_Bot[c].state    = BS_NATIVE;
		g_Bot[c].spot     = -1;
		g_Bot[c].aimValid = false;
		g_Bot[c].enemy    = 0;
	}
	for (int s = 0; s < MAX_SPOTS; s++)
	{
		g_Spots[s].owner = 0;
	}
}

bool Brain_StartPathToSpot(int client, float now)
{
	int s = g_Bot[client].spot;
	if (s < 0 || s >= g_iSpotCount)
	{
		return false;
	}

	float pos[3];
	GetClientAbsOrigin(client, pos);

	int from = NearestCell(pos);
	int to   = g_Spots[s].cell;
	if (from < 0 || to < 0)
	{
		return false;
	}

	int len = FindPath(from, to, g_Bot[client].path);
	if (len == 0)
	{
		return false;
	}

	g_Bot[client].pathLen        = len;
	g_Bot[client].pathPos        = 0;
	g_Bot[client].state          = BS_MOVING;
	g_Bot[client].stuckCount     = 0;
	g_Bot[client].nextStuckCheck = now + 1.0;
	g_Bot[client].releaseUntil   = 0.0;
	g_Bot[client].aimValid       = false;
	CopyVec(pos, g_Bot[client].lastPos);
	CopyVec(pos, g_Bot[client].moveTarget);
	return true;
}

bool Brain_StartContest(int client, float now)
{
	float pos[3];
	GetClientAbsOrigin(client, pos);

	int from = NearestCell(pos);
	if (from < 0 || g_iCPCell < 0)
	{
		return false;
	}

	int len = FindPath(from, g_iCPCell, g_Bot[client].path);
	if (len == 0)
	{
		return false;
	}

	g_Bot[client].pathLen        = len;
	g_Bot[client].pathPos        = 0;
	g_Bot[client].state          = BS_CONTEST;
	g_Bot[client].contestUntil   = now + 12.0;
	g_Bot[client].stuckCount     = 0;
	g_Bot[client].nextStuckCheck = now + 1.0;
	g_Bot[client].releaseUntil   = 0.0;
	g_Bot[client].aimValid       = false;
	CopyVec(pos, g_Bot[client].lastPos);
	CopyVec(pos, g_Bot[client].moveTarget);
	return true;
}

void Brain_GiveUp(int client, float now)
{
	int s = g_Bot[client].spot;
	if (s >= 0 && s < g_iSpotCount)
	{
		g_Spots[s].blockedUntil = now + 20.0;
	}
	g_Bot[client].lastSpot = s;
	Brain_ReleaseSpot(client);
	g_Bot[client].state       = BS_NATIVE;
	g_Bot[client].nativeUntil = now + 6.0;
	g_Bot[client].aimValid    = false;
	DebugLog("%N gave up (stuck), handing control to native AI", client);
}

// Roda a ~10 Hz por bot (chamado de dentro do OnPlayerRunCmd).
void Brain_Think(int client, float now)
{
	UpdateEnemy(client, now);

	int st = g_Bot[client].state;
	if (st == BS_NATIVE)
	{
		return;
	}

	float pos[3];
	GetClientAbsOrigin(client, pos);

	if (st == BS_HOLDING)
	{
		int s = g_Bot[client].spot;
		if (s < 0 || s >= g_iSpotCount || g_Spots[s].owner != client)
		{
			g_Bot[client].state = BS_NATIVE;
			g_Bot[client].spot  = -1;
			return;
		}

		// foi empurrado para longe do spot: volta andando
		if (g_Bot[client].enemy == 0 && Dist2D(pos, g_Spots[s].pos) > 90.0)
		{
			if (!Brain_StartPathToSpot(client, now))
			{
				g_Bot[client].repositionAt = now;   // desiste do spot logo abaixo
			}
			return;
		}

		// varredura de lanes (pre-aim)
		if (now >= g_Bot[client].laneSwitch && g_Spots[s].laneCount > 0)
		{
			g_Bot[client].laneIdx    = (g_Bot[client].laneIdx + 1) % g_Spots[s].laneCount;
			g_Bot[client].laneSwitch = now + GetRandomFloat(1.2, 3.2);
			g_Bot[client].laneJitter = GetRandomFloat(-4.0, 4.0);
		}

		// sem contato ha muito tempo: troca de posicao para nao ficar previsivel
		if (now >= g_Bot[client].repositionAt && now - g_Bot[client].lastContact > 20.0)
		{
			g_Bot[client].lastSpot    = s;
			Brain_ReleaseSpot(client);
			g_Bot[client].state       = BS_NATIVE;
			g_Bot[client].nativeUntil = now;
		}
		return;
	}

	// BS_MOVING / BS_CONTEST: avanca nos waypoints
	while (g_Bot[client].pathPos < g_Bot[client].pathLen)
	{
		float wp[3];
		CellPos(g_Bot[client].path[g_Bot[client].pathPos], wp);
		if (Dist2D(pos, wp) > 48.0)
		{
			break;
		}
		g_Bot[client].pathPos++;
	}

	if (g_Bot[client].pathPos < g_Bot[client].pathLen)
	{
		CellPos(g_Bot[client].path[g_Bot[client].pathPos], g_Bot[client].moveTarget);
	}
	else if (st == BS_CONTEST)
	{
		Brain_EndContest(client, now);
		return;
	}
	else
	{
		int s = g_Bot[client].spot;
		if (s < 0 || s >= g_iSpotCount)
		{
			g_Bot[client].state = BS_NATIVE;
			return;
		}
		CopyVec(g_Spots[s].pos, g_Bot[client].moveTarget);
		if (Dist2D(pos, g_Spots[s].pos) < 40.0)
		{
			g_Bot[client].state        = BS_HOLDING;
			g_Bot[client].holdSince    = now;
			g_Bot[client].laneIdx      = 0;
			g_Bot[client].laneSwitch   = now + 1.5;
			g_Bot[client].laneJitter   = 0.0;
			g_Bot[client].repositionAt = now + GetRandomFloat(40.0, 70.0);
			return;
		}
	}

	if (st == BS_CONTEST && now > g_Bot[client].contestUntil)
	{
		Brain_EndContest(client, now);
		return;
	}

	// detecao de travamento
	if (now >= g_Bot[client].nextStuckCheck)
	{
		g_Bot[client].nextStuckCheck = now + 0.75;
		if (Dist2D(pos, g_Bot[client].lastPos) < 24.0 && g_Bot[client].enemy == 0)
		{
			g_Bot[client].stuckCount++;
		}
		else
		{
			g_Bot[client].stuckCount = 0;
		}
		CopyVec(pos, g_Bot[client].lastPos);

		if (g_Bot[client].stuckCount >= 5)
		{
			if (st == BS_CONTEST)
			{
				Brain_EndContest(client, now);
			}
			else
			{
				Brain_GiveUp(client, now);
			}
		}
	}
}

void Brain_EndContest(int client, float now)
{
	// Mantem o spot; a IA nativa luta no ponto por 8 s e depois a estrategia refaz o caminho.
	g_Bot[client].state       = BS_NATIVE;
	g_Bot[client].nativeUntil = now + 8.0;
	g_Bot[client].aimValid    = false;
}

// Procura um jogador Security visivel. Se perdeu o contato agora, memoriza para
// onde ele estava indo (pre-aim no canto onde ele sumiu).
void UpdateEnemy(int client, float now)
{
	float eye[3], ang[3], fwd[3];
	GetClientEyePosition(client, eye);
	GetClientEyeAngles(client, ang);
	GetAngleVectors(ang, fwd, NULL_VECTOR, NULL_VECTOR);

	int   best     = 0;
	float bestDist = 3500.0;
	float bestPos[3];

	for (int p = 1; p <= MaxClients; p++)
	{
		if (!IsClientInGame(p) || !IsPlayerAlive(p) || GetClientTeam(p) != TEAM_SECURITY)
		{
			continue;
		}

		float tgt[3];
		GetClientAbsOrigin(p, tgt);
		tgt[2] += 50.0;

		float dist = GetVectorDistance(eye, tgt);
		if (dist >= bestDist)
		{
			continue;
		}

		float dir[3];
		SubtractVectors(tgt, eye, dir);
		NormalizeVector(dir, dir);
		if (GetVectorDotProduct(dir, fwd) < 0.34)   // ~140 graus de FOV
		{
			continue;
		}
		if (!HasLineOfSight(eye, tgt))
		{
			continue;
		}

		best     = p;
		bestDist = dist;
		CopyVec(tgt, bestPos);
	}

	if (best > 0)
	{
		bool fresh = (g_Bot[client].enemy == 0);
		g_Bot[client].enemy       = best;
		g_Bot[client].enemySeen   = now;
		g_Bot[client].lastContact = now;
		CopyVec(bestPos, g_Bot[client].enemyPos);
		g_Bot[client].alertUntil  = 0.0;
		if (fresh)
		{
			Brain_Callout(client, bestPos, now);
		}
	}
	else if (g_Bot[client].enemy > 0 && now - g_Bot[client].enemySeen > 0.6)
	{
		// perdeu o alvo: pre-aim onde ele estava indo
		int lost = g_Bot[client].enemy;
		g_Bot[client].enemy = 0;
		if (IsClientInGame(lost) && IsPlayerAlive(lost))
		{
			float vel[3];
			GetEntPropVector(lost, Prop_Data, "m_vecVelocity", vel);
			g_Bot[client].alertPos[0] = g_Bot[client].enemyPos[0] + vel[0] * 0.8;
			g_Bot[client].alertPos[1] = g_Bot[client].enemyPos[1] + vel[1] * 0.8;
			g_Bot[client].alertPos[2] = g_Bot[client].enemyPos[2];
			g_Bot[client].alertUntil  = now + 4.0;
		}
	}
}

// Um bot viu alguem: aliados proximos viram para la.
void Brain_Callout(int caller, const float pos[3], float now)
{
	float cp[3];
	GetClientAbsOrigin(caller, cp);
	for (int b = 1; b <= MaxClients; b++)
	{
		if (b == caller || !IsDefenderBot(b) || g_Bot[b].enemy > 0)
		{
			continue;
		}
		float bp[3];
		GetClientAbsOrigin(b, bp);
		if (GetVectorDistance(bp, cp) > 1800.0)
		{
			continue;
		}
		CopyVec(pos, g_Bot[b].alertPos);
		g_Bot[b].alertUntil  = now + 4.0;
		g_Bot[b].lastContact = now;
	}
}

// ===========================================================================
// Controle de movimento e mira (a cada tick de comando do bot)
// ===========================================================================
public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3], float angles[3],
	int &weapon, int &subtype, int &cmdnum, int &tickcount, int &seed, int mouse[2])
{
	if (!g_bActive || !IsDefenderBot(client))
	{
		return Plugin_Continue;
	}

	float now = GetGameTime();
	if (now >= g_Bot[client].nextThink)
	{
		g_Bot[client].nextThink = now + 0.1;
		Brain_Think(client, now);
	}

	int st = g_Bot[client].state;
	if (st == BS_NATIVE || now < g_Bot[client].releaseUntil)
	{
		g_Bot[client].aimValid = false;
		return Plugin_Continue;
	}

	// --- Inimigo visivel: a IA nativa atira; nos so decidimos se o bot sai ou nao da cobertura.
	bool seen = g_Bot[client].enemy > 0 && (now - g_Bot[client].enemySeen) < 0.5;
	if (seen)
	{
		float pos[3];
		GetClientAbsOrigin(client, pos);
		float dist = GetVectorDistance(pos, g_Bot[client].enemyPos);

		if (st == BS_HOLDING && dist > 350.0)
		{
			FreezeMovement(buttons, vel);
			ApplyStance(client, buttons, now, true);
			g_Bot[client].aimValid = false;
			return Plugin_Changed;
		}

		// em movimento ou em CQB: IA nativa por um instante
		g_Bot[client].releaseUntil = now + ((st == BS_HOLDING) ? 2.0 : 1.5);
		g_Bot[client].aimValid     = false;
		return Plugin_Continue;
	}

	// --- Mira suavizada (pre-aim)
	float wantPitch, wantYaw;
	Brain_DesiredLook(client, now, wantPitch, wantYaw);

	float dt = now - g_Bot[client].lastCmdTime;
	if (!g_Bot[client].aimValid || dt > 0.3)
	{
		float cur[3];
		GetClientEyeAngles(client, cur);
		g_Bot[client].aimPitch = NormAngle(cur[0]);
		g_Bot[client].aimYaw   = cur[1];
		g_Bot[client].aimValid = true;
		dt = 0.015;
	}
	if (dt < 0.001)
	{
		dt = 0.001;
	}
	g_Bot[client].lastCmdTime = now;

	float rate = g_cvTurnRate.FloatValue;
	g_Bot[client].aimYaw   = ApproachAngle(g_Bot[client].aimYaw, wantYaw, rate * dt);
	g_Bot[client].aimPitch = ApproachAngle(g_Bot[client].aimPitch, wantPitch, rate * 0.6 * dt);
	if (g_Bot[client].aimPitch > 89.0)
	{
		g_Bot[client].aimPitch = 89.0;
	}
	else if (g_Bot[client].aimPitch < -89.0)
	{
		g_Bot[client].aimPitch = -89.0;
	}

	angles[0] = g_Bot[client].aimPitch;
	angles[1] = g_Bot[client].aimYaw;

	// --- Movimento / postura
	if (st == BS_HOLDING)
	{
		FreezeMovement(buttons, vel);
		ApplyStance(client, buttons, now, false);
	}
	else
	{
		SteerTo(client, g_Bot[client].moveTarget, g_Bot[client].aimYaw, g_cvMoveSpeed.FloatValue, vel);
		buttons |= IN_FORWARD;
		buttons &= ~(IN_BACK | IN_DUCK);
		if (g_Bot[client].stuckCount >= 2)
		{
			buttons |= IN_JUMP;   // tenta pular obstaculos baixos antes de desistir
		}
	}

	if (g_cvAimMethod.IntValue == 1)
	{
		TeleportEntity(client, NULL_VECTOR, angles, NULL_VECTOR);
	}
	return Plugin_Changed;
}

void FreezeMovement(int &buttons, float vel[3])
{
	vel[0] = 0.0;
	vel[1] = 0.0;
	vel[2] = 0.0;
	buttons &= ~(IN_FORWARD | IN_BACK | IN_MOVELEFT | IN_MOVERIGHT | IN_JUMP | IN_SPEED);
}

// Agachado escondido atras da cobertura; em pe so quando ha alerta (espiar) ou combate.
void ApplyStance(int client, int &buttons, float now, bool inCombat)
{
	int  s    = g_Bot[client].spot;
	bool duck = false;
	if (s >= 0 && s < g_iSpotCount && g_Spots[s].crouch && !inCombat && now >= g_Bot[client].alertUntil)
	{
		duck = true;
	}
	if (inCombat && s >= 0 && s < g_iSpotCount && g_Spots[s].crouch)
	{
		duck = true;   // atira de dentro da cobertura
	}

	if (duck)
	{
		buttons |= IN_DUCK;
	}
	else
	{
		buttons &= ~IN_DUCK;
	}
}

// Decide para onde olhar quando nao ha inimigo visivel.
void Brain_DesiredLook(int client, float now, float &pitch, float &yaw)
{
	float eye[3];
	GetClientEyePosition(client, eye);

	// 1) alerta (tiro ouvido / callout / inimigo que sumiu): mira antecipada no ponto de contato
	if (now < g_Bot[client].alertUntil)
	{
		float ang[3];
		AnglesToPoint(eye, g_Bot[client].alertPos, ang);
		pitch = NormAngle(ang[0]);
		yaw   = ang[1];
		return;
	}

	int s = g_Bot[client].spot;

	// 2) segurando: varre as lanes abertas do spot
	if (g_Bot[client].state == BS_HOLDING && s >= 0 && s < g_iSpotCount && g_Spots[s].laneCount > 0)
	{
		int idx = g_Bot[client].laneIdx;
		if (idx >= g_Spots[s].laneCount)
		{
			idx = 0;
		}
		pitch = 0.0;
		yaw   = g_Spots[s].lanes[idx] + g_Bot[client].laneJitter;
		return;
	}

	// 3) em movimento: olha para onde anda; perto do spot ja encara a primeira lane
	if (s >= 0 && s < g_iSpotCount && g_Spots[s].laneCount > 0 && g_Bot[client].state == BS_MOVING)
	{
		float pos[3];
		GetClientAbsOrigin(client, pos);
		if (Dist2D(pos, g_Spots[s].pos) < 300.0)
		{
			pitch = 0.0;
			yaw   = g_Spots[s].lanes[0];
			return;
		}
	}

	float target[3];
	CopyVec(g_Bot[client].moveTarget, target);
	target[2] = eye[2];
	float ang2[3];
	AnglesToPoint(eye, target, ang2);
	pitch = 0.0;
	yaw   = ang2[1];
}

void SteerTo(int client, const float target[3], float viewYaw, float speed, float vel[3])
{
	float pos[3];
	GetClientAbsOrigin(client, pos);
	float moveYaw = RadToDeg(ArcTangent2(target[1] - pos[1], target[0] - pos[0]));
	float delta   = DegToRad(NormAngle(moveYaw - viewYaw));
	vel[0] = Cosine(delta) * speed;    // frente
	vel[1] = -Sine(delta) * speed;     // + = direita
	vel[2] = 0.0;
}

// ===========================================================================
// Estado do objetivo (CINSObjectiveResource / GameRules)
// ===========================================================================
int GetObjRes()
{
	int ent = FindEntityByClassname(-1, "ins_objective_resource");
	return (ent > 0) ? ent : -1;
}

int GetActivePoint()
{
	int res = GetObjRes();
	if (res < 0 || g_offActive <= 0)
	{
		return -1;
	}
	int cp = GetEntData(res, g_offActive);
	return (cp >= 0 && cp < MAX_CP) ? cp : -1;
}

int GetSecurityOnPoint(int cp)
{
	int res = GetObjRes();
	if (res < 0 || g_offSecCount <= 0 || cp < 0 || cp >= MAX_CP)
	{
		return 0;
	}
	return GetEntData(res, g_offSecCount + 4 * cp);
}

bool GetCPPosition(int cp, float pos[3])
{
	int res = GetObjRes();
	if (res > 0 && g_offCPPos > 0 && cp >= 0 && cp < MAX_CP)
	{
		GetEntDataVector(res, g_offCPPos + 12 * cp, pos);
		if (pos[0] != 0.0 || pos[1] != 0.0 || pos[2] != 0.0)
		{
			return true;
		}
	}

	// Fallback: ordem das entidades point_controlpoint (heuristica; confira com sm_tacbots_dump).
	int ent = -1;
	int i   = 0;
	while ((ent = FindEntityByClassname(ent, "point_controlpoint")) != -1)
	{
		if (i == cp)
		{
			GetEntPropVector(ent, Prop_Data, "m_vecAbsOrigin", pos);
			return true;
		}
		i++;
	}
	return false;
}

// ===========================================================================
// Grid de navegacao (substitui o nav mesh, que o SourceMod nao expoe)
// ===========================================================================
public bool TraceFilter_IgnorePlayers(int entity, int contentsMask)
{
	return entity == 0 || entity > MaxClients;
}

bool HasLineOfSight(const float from[3], const float to[3])
{
	Handle tr = TR_TraceRayFilterEx(from, to, MASK_VISIBLE, RayType_EndPoint, TraceFilter_IgnorePlayers);
	bool clear = TR_GetFraction(tr) >= 0.98;
	delete tr;
	return clear;
}

bool HullFree(const float pos[3])
{
	float p[3];
	CopyVec(pos, p);
	p[2] += 2.0;
	Handle tr = TR_TraceHullFilterEx(p, p, g_vHullMins, g_vHullMaxs, MASK_PLAYERSOLID_BRUSHONLY, TraceFilter_IgnorePlayers);
	bool hit = TR_DidHit(tr);
	delete tr;
	return !hit;
}

bool SnapToGround(float x, float y, float refZ, float &outZ)
{
	float start[3], end[3];
	start[0] = x;  start[1] = y;  start[2] = refZ + 96.0;
	end[0]   = x;  end[1]   = y;  end[2]   = refZ - 160.0;

	Handle tr = TR_TraceRayFilterEx(start, end, MASK_PLAYERSOLID_BRUSHONLY, RayType_EndPoint, TraceFilter_IgnorePlayers);
	bool ok = false;
	if (!TR_StartSolid(tr) && TR_DidHit(tr))
	{
		float hit[3], nrm[3];
		TR_GetEndPosition(hit, tr);
		TR_GetPlaneNormal(tr, nrm);
		if (nrm[2] >= 0.7)
		{
			outZ = hit[2];
			ok   = true;
		}
	}
	delete tr;
	return ok;
}

bool CanTraverse(const float a[3], const float b[3])
{
	if (FloatAbs(a[2] - b[2]) > MAX_SLOPE_DZ)
	{
		return false;
	}

	// hull levantado STEP_LIFT: degraus pequenos nao bloqueiam, caixas/muros sim
	float s[3], e[3];
	float top = (a[2] > b[2]) ? a[2] : b[2];
	s[0] = a[0];  s[1] = a[1];  s[2] = top + STEP_LIFT;
	e[0] = b[0];  e[1] = b[1];  e[2] = top + STEP_LIFT;

	Handle tr = TR_TraceHullFilterEx(s, e, g_vHullMins, g_vMoveMaxs, MASK_PLAYERSOLID_BRUSHONLY, TraceFilter_IgnorePlayers);
	bool blocked = TR_DidHit(tr);
	delete tr;
	if (blocked)
	{
		return false;
	}

	// ha chao no meio do caminho? (evita atravessar buracos/bordas)
	float mid[3];
	mid[0] = (a[0] + b[0]) * 0.5;
	mid[1] = (a[1] + b[1]) * 0.5;
	mid[2] = (a[2] + b[2]) * 0.5;
	float ms[3], me[3];
	CopyVec(mid, ms);  ms[2] += 64.0;
	CopyVec(mid, me);  me[2] -= 64.0;

	tr = TR_TraceRayFilterEx(ms, me, MASK_PLAYERSOLID_BRUSHONLY, RayType_EndPoint, TraceFilter_IgnorePlayers);
	bool ground = false;
	if (TR_DidHit(tr) && !TR_StartSolid(tr))
	{
		float hit[3];
		TR_GetEndPosition(hit, tr);
		ground = FloatAbs(hit[2] - mid[2]) <= 24.0;
	}
	delete tr;
	return ground;
}

void CellPos(int idx, float out[3])
{
	int ix = idx % g_iGridDim;
	int iy = idx / g_iGridDim;
	out[0] = g_flGridX0 + g_flStep * float(ix);
	out[1] = g_flGridY0 + g_flStep * float(iy);
	out[2] = g_GridZ[idx];
}

int NearestCell(const float pos[3])
{
	if (g_iGridDim <= 0)
	{
		return -1;
	}
	int ix = RoundToNearest((pos[0] - g_flGridX0) / g_flStep);
	int iy = RoundToNearest((pos[1] - g_flGridY0) / g_flStep);

	int   best  = -1;
	float bestD = 1.0e9;
	for (int oy = -2; oy <= 2; oy++)
	{
		for (int ox = -2; ox <= 2; ox++)
		{
			int cx = ix + ox;
			int cy = iy + oy;
			if (cx < 0 || cy < 0 || cx >= g_iGridDim || cy >= g_iGridDim)
			{
				continue;
			}
			int idx = cy * g_iGridDim + cx;
			if (!g_GridOK[idx] || FloatAbs(g_GridZ[idx] - pos[2]) > 100.0)
			{
				continue;
			}
			float c[3];
			CellPos(idx, c);
			float d = Dist2D(pos, c);
			if (d < bestD)
			{
				bestD = d;
				best  = idx;
			}
		}
	}
	return best;
}

void BuildGrid()
{
	g_flStep = g_cvStep.FloatValue;
	int dim = RoundToFloor(g_cvRadius.FloatValue * 2.0 / g_flStep) + 1;
	if (dim > MAX_GRID_DIM)
	{
		dim = MAX_GRID_DIM;
	}
	g_iGridDim = dim;
	g_flGridX0 = g_vCP[0] - g_flStep * float(dim - 1) * 0.5;
	g_flGridY0 = g_vCP[1] - g_flStep * float(dim - 1) * 0.5;

	int total = dim * dim;
	for (int i = 0; i < total; i++)
	{
		g_GridOK[i]   = false;
		g_GridEdge[i] = 0;
	}

	// celulas validas: chao andavel, mesmo andar do objetivo, hull livre
	for (int iy = 0; iy < dim; iy++)
	{
		for (int ix = 0; ix < dim; ix++)
		{
			int   idx = iy * dim + ix;
			float x   = g_flGridX0 + g_flStep * float(ix);
			float y   = g_flGridY0 + g_flStep * float(iy);
			float z;
			if (!SnapToGround(x, y, g_vCP[2], z) || FloatAbs(z - g_vCP[2]) > 200.0)
			{
				continue;
			}
			float p[3];
			p[0] = x;  p[1] = y;  p[2] = z;
			if (HullFree(p))
			{
				g_GridOK[idx] = true;
				g_GridZ[idx]  = z;
			}
		}
	}

	// arestas: so as 4 direcoes "para frente"; a reversa e marcada no vizinho
	for (int iy = 0; iy < dim; iy++)
	{
		for (int ix = 0; ix < dim; ix++)
		{
			int idx = iy * dim + ix;
			if (!g_GridOK[idx])
			{
				continue;
			}
			float a[3];
			CellPos(idx, a);
			for (int d = 0; d < 4; d++)
			{
				int nx = ix + g_DirDX[d];
				int ny = iy + g_DirDY[d];
				if (nx < 0 || ny < 0 || nx >= dim || ny >= dim)
				{
					continue;
				}
				int nidx = ny * dim + nx;
				if (!g_GridOK[nidx])
				{
					continue;
				}
				float b[3];
				CellPos(nidx, b);
				if (CanTraverse(a, b))
				{
					g_GridEdge[idx]  |= (1 << d);
					g_GridEdge[nidx] |= (1 << ((d + 4) & 7));
				}
			}
		}
	}

	g_iCPCell = NearestCell(g_vCP);
}

float Heuristic(int a, int b)
{
	int ax = a % g_iGridDim;
	int ay = a / g_iGridDim;
	int bx = b % g_iGridDim;
	int by = b / g_iGridDim;
	int dx = (ax > bx) ? ax - bx : bx - ax;
	int dy = (ay > by) ? ay - by : by - ay;
	int mx = (dx > dy) ? dx : dy;
	int mn = (dx > dy) ? dy : dx;
	return (float(mx) + 0.4142 * float(mn)) * g_flStep;
}

// A* no grid. Devolve o numero de celulas do caminho (sem a celula inicial), 0 se nao ha.
int FindPath(int startCell, int goalCell, int path[MAX_PATH_LEN])
{
	if (startCell == goalCell)
	{
		path[0] = goalCell;
		return 1;
	}

	int total = g_iGridDim * g_iGridDim;
	for (int i = 0; i < total; i++)
	{
		g_bOpen[i]   = false;
		g_bClosed[i] = false;
		g_iParent[i] = -1;
		g_flG[i]     = 0.0;
		g_flF[i]     = 0.0;
	}

	ArrayList open = new ArrayList();
	g_flG[startCell]  = 0.0;
	g_flF[startCell]  = Heuristic(startCell, goalCell);
	g_bOpen[startCell] = true;
	open.Push(startCell);

	bool found = false;
	while (open.Length > 0)
	{
		int   bi = 0;
		float bf = g_flF[open.Get(0)];
		for (int i = 1; i < open.Length; i++)
		{
			int c = open.Get(i);
			if (g_flF[c] < bf)
			{
				bf = g_flF[c];
				bi = i;
			}
		}

		int cur  = open.Get(bi);
		int last = open.Length - 1;
		open.Set(bi, open.Get(last));
		open.Erase(last);
		g_bOpen[cur] = false;

		if (cur == goalCell)
		{
			found = true;
			break;
		}
		g_bClosed[cur] = true;

		for (int d = 0; d < 8; d++)
		{
			if (!(g_GridEdge[cur] & (1 << d)))
			{
				continue;
			}
			int nb = cur + g_DirDY[d] * g_iGridDim + g_DirDX[d];
			if (g_bClosed[nb])
			{
				continue;
			}
			float ng = g_flG[cur] + ((d & 1) ? g_flStep * 1.4142 : g_flStep);
			if (!g_bOpen[nb] || ng < g_flG[nb])
			{
				g_flG[nb]     = ng;
				g_flF[nb]     = ng + Heuristic(nb, goalCell);
				g_iParent[nb] = cur;
				if (!g_bOpen[nb])
				{
					g_bOpen[nb] = true;
					open.Push(nb);
				}
			}
		}
	}
	delete open;

	if (!found)
	{
		return 0;
	}

	int tmp[MAX_PATH_LEN];
	int n = 0;
	int c = goalCell;
	while (c != -1 && n < MAX_PATH_LEN)
	{
		tmp[n++] = c;
		c = g_iParent[c];
	}
	if (c != -1)
	{
		return 0;   // caminho longo demais
	}

	int len = 0;
	for (int i = n - 2; i >= 0; i--)   // n-1 e a celula inicial
	{
		path[len++] = tmp[i];
	}
	return len;
}

// ===========================================================================
// Geracao dos spots de cobertura
// ===========================================================================

// Pontos de onde se espera que a ameaca chegue: centroide dos jogadores (limitado)
// + extremidades das lanes mais abertas a partir do objetivo.
int CollectThreatPoints(float pts[MAX_THREATS][3])
{
	int n = 0;

	if (g_bHaveThreat)
	{
		float dir[3];
		SubtractVectors(g_vThreat, g_vCP, dir);
		dir[2] = 0.0;
		float len = NormalizeVector(dir, dir);
		if (len > 1.0)
		{
			float use = (len > THREAT_MAX_DIST) ? THREAT_MAX_DIST : len;
			pts[n][0] = g_vCP[0] + dir[0] * use;
			pts[n][1] = g_vCP[1] + dir[1] * use;
			pts[n][2] = g_vCP[2] + 50.0;
			n++;
		}
	}

	float origin[3];
	CopyVec(g_vCP, origin);
	origin[2] += 56.0;

	float dists[16];
	for (int i = 0; i < 16; i++)
	{
		float yaw = 22.5 * float(i);
		float end[3];
		end[0] = origin[0] + Cosine(DegToRad(yaw)) * LANE_RAY_LEN;
		end[1] = origin[1] + Sine(DegToRad(yaw)) * LANE_RAY_LEN;
		end[2] = origin[2];
		Handle tr = TR_TraceRayFilterEx(origin, end, MASK_VISIBLE, RayType_EndPoint, TraceFilter_IgnorePlayers);
		dists[i] = TR_GetFraction(tr) * LANE_RAY_LEN;
		delete tr;
	}

	float pickedYaw[MAX_THREATS];
	int   pc = 0;
	while (n < MAX_THREATS)
	{
		int   best  = -1;
		float bestD = 500.0;
		for (int i = 0; i < 16; i++)
		{
			if (dists[i] <= bestD)
			{
				continue;
			}
			float yaw = 22.5 * float(i);
			bool  sep = true;
			for (int k = 0; k < pc; k++)
			{
				if (FloatAbs(NormAngle(yaw - pickedYaw[k])) < 45.0)
				{
					sep = false;
					break;
				}
			}
			if (sep)
			{
				best  = i;
				bestD = dists[i];
			}
		}
		if (best == -1)
		{
			break;
		}
		float yaw = 22.5 * float(best);
		pickedYaw[pc++] = yaw;
		pts[n][0] = origin[0] + Cosine(DegToRad(yaw)) * dists[best] * 0.85;
		pts[n][1] = origin[1] + Sine(DegToRad(yaw)) * dists[best] * 0.85;
		pts[n][2] = g_vCP[2] + 50.0;
		n++;
	}
	return n;
}

void BuildSpots()
{
	g_iSpotCount = 0;
	g_iCandCount = 0;

	float threats[MAX_THREATS][3];
	int   tc = CollectThreatPoints(threats);

	float cpEye[3];
	CopyVec(g_vCP, cpEye);
	cpEye[2] += 48.0;

	int total = g_iGridDim * g_iGridDim;
	for (int idx = 0; idx < total; idx++)
	{
		if (!g_GridOK[idx])
		{
			continue;
		}
		float p[3];
		CellPos(idx, p);

		float d = Dist2D(p, g_vCP);
		if (d < SPOT_MIN_DIST || d > SPOT_MAX_DIST || FloatAbs(p[2] - g_vCP[2]) > 150.0)
		{
			continue;
		}

		int role = (d <= ANCHOR_MAX_DIST) ? ROLE_ANCHOR : ROLE_OVERWATCH;

		float eyeS[3], eyeD[3];
		CopyVec(p, eyeS);  eyeS[2] += g_flEyeStand;
		CopyVec(p, eyeD);  eyeD[2] += g_flEyeDuck;

		bool los = HasLineOfSight(eyeS, cpEye);
		if (role == ROLE_ANCHOR && !los)
		{
			continue;   // anchor precisa enxergar o ponto
		}

		int seenStand = 0;
		int seenDuck  = 0;
		for (int t = 0; t < tc; t++)
		{
			if (HasLineOfSight(eyeS, threats[t]))
			{
				seenStand++;
			}
			if (HasLineOfSight(eyeD, threats[t]))
			{
				seenDuck++;
			}
		}
		if (role == ROLE_OVERWATCH && !los && seenStand == 0)
		{
			continue;   // overwatch que nao ve nada nao serve
		}

		float exS = (tc > 0) ? float(seenStand) / float(tc) : 0.0;
		float exD = (tc > 0) ? float(seenDuck) / float(tc) : 0.0;

		// bom spot: ve o ponto/lanes, mas agachado fica escondido da ameaca
		float score = (los ? 1.0 : 0.0) + (1.0 - exD) * 1.2 + (exS - exD) * 0.8;
		if (role == ROLE_OVERWATCH)
		{
			score += exS * 0.6;
		}
		else
		{
			score += (1.0 - d / ANCHOR_MAX_DIST) * 0.3;
		}
		if (score <= 0.0)
		{
			continue;
		}

		int c = g_iCandCount++;
		g_CandCell[c]   = idx;
		g_CandScore[c]  = score;
		g_CandRole[c]   = role;
		g_CandCrouch[c] = (exS > exD);
		g_CandUsed[c]   = false;
	}

	// selecao gulosa por score com separacao minima
	int anchors   = 0;
	int overwatch = 0;
	while (g_iSpotCount < MAX_SPOTS)
	{
		int   best      = -1;
		float bestScore = 0.0;
		for (int i = 0; i < g_iCandCount; i++)
		{
			if (g_CandUsed[i] || g_CandScore[i] <= bestScore)
			{
				continue;
			}
			if (g_CandRole[i] == ROLE_ANCHOR && anchors >= MAX_ANCHOR_SPOTS)
			{
				continue;
			}
			if (g_CandRole[i] == ROLE_OVERWATCH && overwatch >= MAX_OVERWATCH_SPOTS)
			{
				continue;
			}

			float cpos[3];
			CellPos(g_CandCell[i], cpos);
			bool tooClose = false;
			for (int s = 0; s < g_iSpotCount; s++)
			{
				if (Dist2D(cpos, g_Spots[s].pos) < SPOT_SEPARATION)
				{
					tooClose = true;
					break;
				}
			}
			if (tooClose)
			{
				g_CandUsed[i] = true;
				continue;
			}
			best      = i;
			bestScore = g_CandScore[i];
		}
		if (best == -1)
		{
			break;
		}
		g_CandUsed[best] = true;

		int n = g_iSpotCount++;
		CellPos(g_CandCell[best], g_Spots[n].pos);
		g_Spots[n].cell         = g_CandCell[best];
		g_Spots[n].role         = g_CandRole[best];
		g_Spots[n].score        = g_CandScore[best];
		g_Spots[n].crouch       = g_CandCrouch[best];
		g_Spots[n].owner        = 0;
		g_Spots[n].blockedUntil = 0.0;
		g_Spots[n].laneCount    = 0;
		Spot_ComputeLanes(n, threats, tc);

		if (g_Spots[n].role == ROLE_ANCHOR)
		{
			anchors++;
		}
		else
		{
			overwatch++;
		}
	}
}

// Lanes = direcoes abertas a partir do spot, ponderadas pelo alinhamento com a ameaca.
void Spot_ComputeLanes(int s, const float threats[MAX_THREATS][3], int tc)
{
	float eye[3];
	CopyVec(g_Spots[s].pos, eye);
	eye[2] += g_flEyeStand;

	float weights[LANE_RAYS];
	for (int i = 0; i < LANE_RAYS; i++)
	{
		float yaw = 360.0 / float(LANE_RAYS) * float(i);
		float dir[3], end[3];
		dir[0] = Cosine(DegToRad(yaw));
		dir[1] = Sine(DegToRad(yaw));
		dir[2] = 0.0;
		end[0] = eye[0] + dir[0] * LANE_RAY_LEN;
		end[1] = eye[1] + dir[1] * LANE_RAY_LEN;
		end[2] = eye[2];

		Handle tr = TR_TraceRayFilterEx(eye, end, MASK_VISIBLE, RayType_EndPoint, TraceFilter_IgnorePlayers);
		float dist = TR_GetFraction(tr) * LANE_RAY_LEN;
		delete tr;

		float align = 0.0;
		for (int t = 0; t < tc; t++)
		{
			float to[3];
			SubtractVectors(threats[t], eye, to);
			to[2] = 0.0;
			NormalizeVector(to, to);
			float a = GetVectorDotProduct(dir, to);
			if (a > align)
			{
				align = a;
			}
		}
		weights[i] = (dist >= LANE_MIN_LEN) ? (dist / LANE_RAY_LEN) * (0.4 + 0.6 * align) : 0.0;
	}

	int   count = 0;
	float yaws[MAX_LANES];
	float toCP = YawTo(eye, g_vCP);

	if (g_Spots[s].role == ROLE_ANCHOR)
	{
		yaws[count++] = toCP;   // anchors sempre cobrem o ponto
	}

	while (count < MAX_LANES)
	{
		int   best = -1;
		float bw   = 0.0;
		for (int i = 0; i < LANE_RAYS; i++)
		{
			if (weights[i] <= bw)
			{
				continue;
			}
			float y   = 360.0 / float(LANE_RAYS) * float(i);
			bool  sep = true;
			for (int k = 0; k < count; k++)
			{
				if (FloatAbs(NormAngle(y - yaws[k])) < 40.0)
				{
					sep = false;
					break;
				}
			}
			if (sep)
			{
				best = i;
				bw   = weights[i];
			}
		}
		if (best == -1)
		{
			break;
		}
		yaws[count++] = 360.0 / float(LANE_RAYS) * float(best);
	}

	if (count == 0)
	{
		yaws[count++] = toCP;
	}

	g_Spots[s].laneCount = count;
	for (int i = 0; i < count; i++)
	{
		g_Spots[s].lanes[i] = yaws[i];
	}
}

// ===========================================================================
// Utilitarios
// ===========================================================================
void CopyVec(const float src[3], float dst[3])
{
	dst[0] = src[0];
	dst[1] = src[1];
	dst[2] = src[2];
}

float Dist2D(const float a[3], const float b[3])
{
	float dx = a[0] - b[0];
	float dy = a[1] - b[1];
	return SquareRoot(dx * dx + dy * dy);
}

float NormAngle(float a)
{
	while (a > 180.0)
	{
		a -= 360.0;
	}
	while (a < -180.0)
	{
		a += 360.0;
	}
	return a;
}

float ApproachAngle(float cur, float target, float maxStep)
{
	float d = NormAngle(target - cur);
	if (d > maxStep)
	{
		d = maxStep;
	}
	else if (d < -maxStep)
	{
		d = -maxStep;
	}
	return NormAngle(cur + d);
}

float YawTo(const float from[3], const float to[3])
{
	return RadToDeg(ArcTangent2(to[1] - from[1], to[0] - from[0]));
}

void AnglesToPoint(const float from[3], const float to[3], float ang[3])
{
	float v[3];
	SubtractVectors(to, from, v);
	GetVectorAngles(v, ang);
}

void DebugLog(const char[] fmt, any ...)
{
	if (!g_cvDebug.BoolValue)
	{
		return;
	}
	char buffer[256];
	VFormat(buffer, sizeof(buffer), fmt, 2);
	PrintToServer("[TacBots] %s", buffer);
}
