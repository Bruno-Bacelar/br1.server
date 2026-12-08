#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>

#define SCREAM_GRENADE  0
#define SCREAM_FIRE     1
#define SCREAM_GAS      2
#define SCREAM_BURN     3
#define SCREAM_COUNT    4

#define TEAM_SECURITY   2
#define TEAM_INSURGENT  3

char g_sGrenadeSounds[][] =
{
    "player/voice/botsurvival/leader/incominggrenade9.ogg",
    "player/voice/botsurvival/subordinate/incominggrenade9.ogg",
    "player/voice/botsurvival/leader/incominggrenade4.ogg",
    "player/voice/botsurvival/subordinate/incominggrenade4.ogg",
    "player/voice/botsurvival/subordinate/incominggrenade35.ogg",
    "player/voice/botsurvival/subordinate/incominggrenade34.ogg",
    "player/voice/botsurvival/subordinate/incominggrenade33.ogg",
    "player/voice/botsurvival/subordinate/incominggrenade23.ogg",
    "player/voice/botsurvival/leader/incominggrenade2.ogg",
    "player/voice/botsurvival/leader/incominggrenade13.ogg",
    "player/voice/botsurvival/leader/incominggrenade12.ogg",
    "player/voice/botsurvival/leader/incominggrenade11.ogg",
    "player/voice/botsurvival/leader/incominggrenade10.ogg",
    "player/voice/botsurvival/leader/incominggrenade18.ogg",
    "player/voice/botsurvival/leader/incominggrenade3.ogg",
    "player/voice/botsurvival/leader/incominggrenade8.ogg",
    "player/voice/botsurvival/leader/incominggrenade32.ogg",
    "player/voice/botsurvival/subordinate/incominggrenade20.ogg",
    "player/voice/botsurvival/subordinate/incominggrenade10.ogg",
    "player/voice/botsurvival/subordinate/incominggrenade3.ogg"
};

char g_sFireSounds[][] =
{
    "player/voice/responses/security/subordinate/damage/molotov_incendiary_detonated7.ogg",
    "player/voice/responses/security/leader/damage/molotov_incendiary_detonated6.ogg",
    "player/voice/responses/security/subordinate/damage/molotov_incendiary_detonated6.ogg",
    "player/voice/responses/security/leader/damage/molotov_incendiary_detonated5.ogg",
    "player/voice/responses/security/leader/damage/molotov_incendiary_detonated4.ogg"
};

char g_sGasSounds[][] =
{
    "player/focus_gasp_01.wav",
    "player/focus_gasp_02.wav",
    "player/focus_gasp_03.wav",
    "player/focus_gasp_04.wav",
    "player/focus_gasp_05.wav",
    "player/focus_gasp.wav"
};

char g_sBurnSounds[][] =
{
    "player/voice/botsurvival/subordinate/flashbanged15.ogg",
    "player/voice/botsurvival/subordinate/flashbanged4.ogg",
    "player/voice/botsurvival/subordinate/flashbanged8.ogg",
    "player/voice/botsurvival/subordinate/incominggrenade21.ogg",
    "player/voice/botsurvival/leader/flashbanged10.ogg",
    "player/voice/botsurvival/leader/flashbanged11.ogg",
    "player/voice/botsurvival/leader/flashbanged12.ogg",
    "player/voice/botsurvival/leader/flashbanged21.ogg",
    "player/voice/botsurvival/leader/incomminggrenade17.ogg",
    "player/voice/botsurvival/leader/incomminggrenade26.ogg",
    "player/voice/botsurvival/leader/incomminggrenade32.ogg"
};

// Sons usados pelo time Insurgent (time 3) ao gritar "granada"
char g_sBotGrenadeSounds[][] =
{
    "player/voice/bot/leader/incominggrenade11.ogg",
    "player/voice/bot/leader/incominggrenade12.ogg",
    "player/voice/bot/leader/incominggrenade13.ogg",
    "player/voice/bot/leader/incominggrenade17.ogg",
    "player/voice/bot/subordinate/incominggrenade1.ogg",
    "player/voice/bot/subordinate/incominggrenade11.ogg",
    "player/voice/bot/subordinate/incominggrenade13.ogg",
    "player/voice/bot/leader/incominggrenade22.ogg",
    "player/voice/bot/leader/incominggrenade23.ogg",
    "player/voice/bot/leader/incominggrenade3.ogg",
    "player/voice/bot/leader/incominggrenade6.ogg",
    "player/voice/bot/leader/incominggrenade7.ogg",
    "player/voice/bot/leader/incominggrenade9.ogg",
    "player/voice/bot/subordinate/incominggrenade15.ogg",
    "player/voice/bot/subordinate/incominggrenade16.ogg",
    "player/voice/bot/subordinate/incominggrenade19.ogg",
    "player/voice/bot/subordinate/incominggrenade2.ogg",
    "player/voice/bot/subordinate/incominggrenade3.ogg",
    "player/voice/bot/subordinate/incominggrenade5.ogg",
    "player/voice/bot/leader/incominggrenade26.ogg"
};

float g_fCooldown[SCREAM_COUNT][MAXPLAYERS + 1];

ConVar g_cvEnabled;
ConVar g_cvAllowBots;
ConVar g_cvTeamCheck;
ConVar g_cvDebug;

ConVar g_cvGrenCooldown;
ConVar g_cvFireCooldown;
ConVar g_cvGasCooldown;
ConVar g_cvBurnCooldown;

ConVar g_cvGrenDistance;
ConVar g_cvFireDistance;
ConVar g_cvGasDistance;

public Plugin myinfo =
{
    name        = "[INS] Yells Grenade",
    author      = "",
    description = "Jogadores gritam quando o inimigo joga granada, molotov ou gas perto deles",
    version     = "5.0",
    url         = ""
};

public void OnPluginStart()
{
    g_cvEnabled      = CreateConVar("sm_yell_enabled", "1", "Ativa ou desativa o plugin (0 = desativado, 1 = ativado).", _, true, 0.0, true, 1.0);
    g_cvAllowBots    = CreateConVar("sm_yell_bots_enabled", "1", "Permite que bots gritem (0 = nao, 1 = sim).", _, true, 0.0, true, 1.0);
    g_cvTeamCheck    = CreateConVar("sm_yell_team_check", "1", "1 = so grita quando a granada e de um INIMIGO. 0 = grita para qualquer granada (menos a propria).", _, true, 0.0, true, 1.0);
    g_cvDebug        = CreateConVar("sm_yell_debug", "0", "Mostra mensagens de diagnostico no console do servidor (0 = nao, 1 = sim).", _, true, 0.0, true, 1.0);

    g_cvGrenCooldown = CreateConVar("sm_yell_grenade_cooldown", "5.0", "Tempo (s) entre gritos de granada.", _, true, 0.5);
    g_cvFireCooldown = CreateConVar("sm_yell_fire_cooldown", "17.0", "Tempo (s) entre gritos de molotov/incendiaria.", _, true, 0.5);
    g_cvGasCooldown  = CreateConVar("sm_yell_gas_cooldown", "3.0", "Tempo (s) entre gritos de gas.", _, true, 0.5);
    g_cvBurnCooldown = CreateConVar("sm_yell_burn_cooldown", "2.0", "Tempo (s) entre gritos ao pegar fogo.", _, true, 0.5);

    g_cvGrenDistance = CreateConVar("sm_yell_grenade_distance", "370.0", "Distancia maxima para gritar por granada.", _, true, 1.0);
    g_cvFireDistance = CreateConVar("sm_yell_fire_distance", "290.0", "Distancia maxima para gritar por molotov/incendiaria.", _, true, 1.0);
    g_cvGasDistance  = CreateConVar("sm_yell_gas_distance", "350.0", "Distancia maxima para gritar por gas.", _, true, 1.0);

    AutoExecConfig(true, "ins_yells_grenade");
}

void PrecacheSoundList(char[][] list, int count)
{
    for (int i = 0; i < count; i++)
    {
        if (!PrecacheSound(list[i], true) && g_cvDebug.BoolValue)
            PrintToServer("[YellGrenade][DEBUG] Falha no PrecacheSound: %s", list[i]);
    }
}

public void OnMapStart()
{
    PrecacheSoundList(g_sGrenadeSounds, sizeof(g_sGrenadeSounds));
    PrecacheSoundList(g_sFireSounds, sizeof(g_sFireSounds));
    PrecacheSoundList(g_sGasSounds, sizeof(g_sGasSounds));
    PrecacheSoundList(g_sBurnSounds, sizeof(g_sBurnSounds));
    PrecacheSoundList(g_sBotGrenadeSounds, sizeof(g_sBotGrenadeSounds));

    for (int client = 1; client <= MaxClients; client++)
        ResetClientCooldowns(client);
}

public void OnClientPutInServer(int client)
{
    ResetClientCooldowns(client);
}

public void OnClientDisconnect(int client)
{
    ResetClientCooldowns(client);
}

void ResetClientCooldowns(int client)
{
    for (int i = 0; i < SCREAM_COUNT; i++)
        g_fCooldown[i][client] = -999.0;
}

public void OnEntityCreated(int entity, const char[] classname)
{
    if (entity <= 0 || !g_cvEnabled.BoolValue)
        return;

    if (StrEqual(classname, "grenade_m67") || StrEqual(classname, "grenade_f1"))
        TrackEntity(entity, SCREAM_GRENADE, 0.5);
    else if (StrEqual(classname, "grenade_molotov") || StrEqual(classname, "grenade_anm14"))
        TrackEntity(entity, SCREAM_FIRE, 0.2);
    else if (StrEqual(classname, "grenade_riotgas"))
        TrackEntity(entity, SCREAM_GAS, 1.5);
    else if (StrEqual(classname, "entityflame"))
        TrackEntity(entity, SCREAM_BURN, 0.5);
}

void TrackEntity(int entity, int screamType, float interval)
{
    DataPack pack = new DataPack();
    pack.WriteCell(EntIndexToEntRef(entity));
    pack.WriteCell(screamType);
    CreateTimer(interval, Timer_Check, pack, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE | TIMER_DATA_HNDL_CLOSE);
}

public Action Timer_Check(Handle timer, DataPack pack)
{
    pack.Reset();
    int entRef     = pack.ReadCell();
    int screamType = pack.ReadCell();

    int entity = EntRefToEntIndex(entRef);
    if (entity == INVALID_ENT_REFERENCE || !IsValidEntity(entity))
        return Plugin_Stop;

    if (!g_cvEnabled.BoolValue)
        return Plugin_Continue;

    if (screamType == SCREAM_BURN)
        CheckBurning(entity);
    else
        CheckProjectile(entity, screamType);

    return Plugin_Continue;
}

// Descobre quem jogou a granada (tenta m_hThrower e depois m_hOwnerEntity)
int GetProjectileOwner(int entity)
{
    int owner = -1;

    if (HasEntProp(entity, Prop_Send, "m_hThrower"))
        owner = GetEntPropEnt(entity, Prop_Send, "m_hThrower");

    if (owner < 1 || owner > MaxClients)
    {
        if (HasEntProp(entity, Prop_Send, "m_hOwnerEntity"))
            owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
    }

    if (owner < 1 || owner > MaxClients || !IsClientInGame(owner))
        return -1;

    return owner;
}

void CheckProjectile(int entity, int screamType)
{
    int owner = GetProjectileOwner(entity);
    if (owner == -1)
        return;

    int ownerTeam = GetClientTeam(owner);
    if (ownerTeam < TEAM_SECURITY)
        return;

    float maxDist, cooldown;
    switch (screamType)
    {
        case SCREAM_GRENADE: { maxDist = g_cvGrenDistance.FloatValue; cooldown = g_cvGrenCooldown.FloatValue; }
        case SCREAM_FIRE:    { maxDist = g_cvFireDistance.FloatValue; cooldown = g_cvFireCooldown.FloatValue; }
        case SCREAM_GAS:     { maxDist = g_cvGasDistance.FloatValue;  cooldown = g_cvGasCooldown.FloatValue;  }
        default: return;
    }

    float fEntOrigin[3], fPlayerOrigin[3];
    GetEntPropVector(entity, Prop_Data, "m_vecAbsOrigin", fEntOrigin);

    bool allowBots = g_cvAllowBots.BoolValue;
    bool teamCheck = g_cvTeamCheck.BoolValue;
    float now = GetGameTime();

    for (int client = 1; client <= MaxClients; client++)
    {
        if (client == owner)
            continue;
        if (!IsClientInGame(client) || !IsPlayerAlive(client))
            continue;
        if (!allowBots && IsFakeClient(client))
            continue;

        int team = GetClientTeam(client);
        if (team < TEAM_SECURITY)
            continue;

        // Respeita os times: so o INIMIGO de quem jogou grita
        if (teamCheck && team == ownerTeam)
            continue;

        if ((now - g_fCooldown[screamType][client]) < cooldown)
            continue;

        GetClientAbsOrigin(client, fPlayerOrigin);
        if (GetVectorDistance(fPlayerOrigin, fEntOrigin) <= maxDist)
        {
            g_fCooldown[screamType][client] = now;
            TriggerScream(client, screamType);
        }
    }
}

// entityflame fica "grudada" em quem esta pegando fogo
void CheckBurning(int entity)
{
    if (!HasEntProp(entity, Prop_Send, "m_hEntAttached"))
        return;

    int client = GetEntPropEnt(entity, Prop_Send, "m_hEntAttached");
    if (client < 1 || client > MaxClients || !IsClientInGame(client) || !IsPlayerAlive(client))
        return;
    if (!g_cvAllowBots.BoolValue && IsFakeClient(client))
        return;
    if (GetClientTeam(client) != TEAM_SECURITY)
        return;

    float now = GetGameTime();
    if ((now - g_fCooldown[SCREAM_BURN][client]) < g_cvBurnCooldown.FloatValue)
        return;

    g_fCooldown[SCREAM_BURN][client] = now;
    TriggerScream(client, SCREAM_BURN);
}

void PlayRandomSound(int client, char[][] list, int count, int screamType)
{
    int idx = GetRandomInt(0, count - 1);
    EmitSoundToAll(list[idx], client, SNDCHAN_VOICE, SNDLEVEL_GUNFIRE, SND_NOFLAGS, SNDVOL_NORMAL, SNDPITCH_NORMAL);

    if (g_cvDebug.BoolValue)
        PrintToServer("[YellGrenade][DEBUG] Tipo %d: %N (time %d) -> %s", screamType, client, GetClientTeam(client), list[idx]);
}

void TriggerScream(int client, int screamType)
{
    bool security = (GetClientTeam(client) == TEAM_SECURITY);

    switch (screamType)
    {
        case SCREAM_GRENADE:
        {
            if (security) PlayRandomSound(client, g_sGrenadeSounds, sizeof(g_sGrenadeSounds), screamType);
            else          PlayRandomSound(client, g_sBotGrenadeSounds, sizeof(g_sBotGrenadeSounds), screamType);
        }
        case SCREAM_FIRE:
        {
            if (security) PlayRandomSound(client, g_sFireSounds, sizeof(g_sFireSounds), screamType);
            else          PlayRandomSound(client, g_sBotGrenadeSounds, sizeof(g_sBotGrenadeSounds), screamType);
        }
        case SCREAM_GAS:  PlayRandomSound(client, g_sGasSounds, sizeof(g_sGasSounds), screamType);
        case SCREAM_BURN: PlayRandomSound(client, g_sBurnSounds, sizeof(g_sBurnSounds), screamType);
    }
}
