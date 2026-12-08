#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>

#define PLUGIN_VERSION "1.1.0"

public Plugin myinfo =
{
    name        = "[Insurgency] Checkpoint Bleed System",
    author      = "AI Collaborator",
    description = "Configurable bleed-to-death chance on bullet/explosive hits with screen red tint and admin/server command.",
    version     = PLUGIN_VERSION,
    url         = ""
};

// ConVars configuráveis
ConVar g_cvEnabled;
ConVar g_cvBleedChance;          // Chance (%) de iniciar sangramento ao levar tiro
ConVar g_cvExplosiveChance;      // Chance (%) de iniciar sangramento ao sobreviver a granada/RPG/explosivo
ConVar g_cvTickInterval;         // Intervalo (segundos) entre ticks de dano do sangramento
ConVar g_cvTickDamage;           // Dano por tick
ConVar g_cvFatalToDeath;         // 1 = sangra até morrer; 0 = para ao chegar a 1 HP
ConVar g_cvScreenAlpha;          // Intensidade máxima do avermelhamento (0-255)
ConVar g_cvCheckpointOnly;       // 1 = apenas no modo checkpoint; 0 = qualquer modo

// Estado por jogador
bool   g_bBleeding[MAXPLAYERS + 1];
Handle g_hBleedTimer[MAXPLAYERS + 1];
int    g_iBleedTicks[MAXPLAYERS + 1];

public void OnPluginStart()
{
    LoadTranslations("common.phrases");

    CreateConVar("sm_ins_bleed_version", PLUGIN_VERSION, "Checkpoint Bleed System version", FCVAR_SPONLY | FCVAR_DONTRECORD | FCVAR_NOTIFY);

    g_cvEnabled         = CreateConVar("sm_ins_bleed_enabled", "1", "Ativa (1) ou desativa (0) o sistema de sangramento.", FCVAR_NOTIFY, true, 0.0, true, 1.0);
    g_cvBleedChance     = CreateConVar("sm_ins_bleed_chance", "25.0", "Chance percentual (0.0 a 100.0) de comecar a sangrar ao ser atingido por tiro.", FCVAR_NOTIFY, true, 0.0, true, 100.0);
    g_cvExplosiveChance = CreateConVar("sm_ins_bleed_explosive_chance", "45.0", "Chance percentual (0.0 a 100.0) de comecar a sangrar ao sobreviver a granada, RPG ou explosao.", FCVAR_NOTIFY, true, 0.0, true, 100.0);
    g_cvTickInterval    = CreateConVar("sm_ins_bleed_interval", "1.0", "Intervalo em segundos entre cada tick de sangramento.", FCVAR_NOTIFY, true, 0.2, true, 10.0);
    g_cvTickDamage      = CreateConVar("sm_ins_bleed_damage", "5.0", "Dano causado a cada tick de sangramento.", FCVAR_NOTIFY, true, 0.5, true, 100.0);
    g_cvFatalToDeath    = CreateConVar("sm_ins_bleed_fatal", "1", "1 = sangra ate a morte; 0 = deixa o jogador com 1 de vida.", FCVAR_NOTIFY, true, 0.0, true, 1.0);
    g_cvScreenAlpha     = CreateConVar("sm_ins_bleed_red_alpha", "85", "Intensidade do avermelhamento da tela (0 a 255).", FCVAR_NOTIFY, true, 0.0, true, 255.0);
    g_cvCheckpointOnly  = CreateConVar("sm_ins_bleed_checkpoint_only", "1", "1 = aplica apenas no modo Checkpoint; 0 = qualquer modo.", FCVAR_NOTIFY, true, 0.0, true, 1.0);

    // Comando acessível via console do servidor (RCON) e admins com flag SLAY
    RegAdminCmd("sm_bleed", Command_ForceBleed, ADMFLAG_SLAY, "Causa sangramento em um jogador. Uso: sm_bleed <alvo>");

    AutoExecConfig(true, "ins_checkpoint_bleed");

    HookEvent("player_death", Event_PlayerDeath, EventHookMode_Post);
    HookEvent("player_spawn", Event_PlayerSpawn, EventHookMode_Post);
    HookEvent("round_start",  Event_RoundStart,  EventHookMode_PostNoCopy);

    for (int i = 1; i <= MaxClients; i++)
    {
        if (IsClientInGame(i))
        {
            OnClientPutInServer(i);
        }
    }
}

public void OnClientPutInServer(int client)
{
    ResetPlayerBleed(client);
    SDKHook(client, SDKHook_OnTakeDamage, OnTakeDamage);
    SDKHook(client, SDKHook_OnTakeDamagePost, OnTakeDamagePost);
}

public void OnClientDisconnect(int client)
{
    ResetPlayerBleed(client);
    SDKUnhook(client, SDKHook_OnTakeDamage, OnTakeDamage);
    SDKUnhook(client, SDKHook_OnTakeDamagePost, OnTakeDamagePost);
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    for (int i = 1; i <= MaxClients; i++)
    {
        ResetPlayerBleed(i);
    }
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (IsValidClient(client))
    {
        ResetPlayerBleed(client);
    }
}

public void Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
    int client = GetClientOfUserId(event.GetInt("userid"));
    if (IsValidClient(client))
    {
        ResetPlayerBleed(client);
        ClearScreenFade(client);
    }
}

public Action Command_ForceBleed(int client, int args)
{
    if (args < 1)
    {
        ReplyToCommand(client, "[SM] Uso: sm_bleed <nome|#userid|@alvo>");
        return Plugin_Handled;
    }

    char targetArg[64];
    GetCmdArg(1, targetArg, sizeof(targetArg));

    char targetName[MAX_TARGET_LENGTH];
    int targetList[MAXPLAYERS];
    bool tnIsMl;

    int targetCount = ProcessTargetString(
        targetArg,
        client,
        targetList,
        MAXPLAYERS,
        COMMAND_FILTER_ALIVE,
        targetName,
        sizeof(targetName),
        tnIsMl
    );

    if (targetCount <= 0)
    {
        ReplyToTargetError(client, targetCount);
        return Plugin_Handled;
    }

    for (int i = 0; i < targetCount; i++)
    {
        int target = targetList[i];
        StartBleeding(target, client, false);
    }

    if (tnIsMl)
    {
        ShowActivity2(client, "[SM] ", "Causou sangramento em %t.", targetName);
    }
    else
    {
        ShowActivity2(client, "[SM] ", "Causou sangramento em %s.", targetName);
    }

    return Plugin_Handled;
}

public Action OnTakeDamage(int victim, int &attacker, int &inflictor, float &damage, int &damagetype, int &weapon, float damageForce[3], float damagePosition[3], int damagecustom)
{
    // Mantido caso seja necessário interceptar modificações futuras antes do dano
    return Plugin_Continue;
}

// Usando OnTakeDamagePost garante que verificamos se o player REALMENTE sobreviveu ao dano (especialmente granada/RPG)
public void OnTakeDamagePost(int victim, int attacker, int inflictor, float damage, int damagetype, int weapon, const float damageForce[3], const float damagePosition[3])
{
    if (!g_cvEnabled.BoolValue || damage <= 0.0)
    {
        return;
    }

    if (!IsValidClient(victim) || !IsPlayerAlive(victim) || GetClientHealth(victim) <= 0)
    {
        return;
    }

    if (g_cvCheckpointOnly.BoolValue && !IsCheckpointMode())
    {
        return;
    }

    // Ignora dano gerado pelo próprio tick de sangramento
    if ((damagetype & DMG_PREVENT_PHYSICS_FORCE) && inflictor == victim)
    {
        return;
    }

    bool isExplosive = IsExplosiveDamage(damagetype, inflictor, weapon);
    bool isBullet    = (!isExplosive) && IsBulletDamage(damagetype, attacker, inflictor, weapon);

    if (!isBullet && !isExplosive)
    {
        return;
    }

    float chance = isExplosive ? g_cvExplosiveChance.FloatValue : g_cvBleedChance.FloatValue;
    if (chance <= 0.0)
    {
        return;
    }

    if (!g_bBleeding[victim])
    {
        float roll = GetRandomFloat(0.0, 100.0);
        if (roll <= chance)
        {
            StartBleeding(victim, attacker, isExplosive);
        }
    }
    else
    {
        ApplyBleedRedTint(victim, true);
    }
}

bool IsExplosiveDamage(int damagetype, int inflictor, int weapon)
{
    if (damagetype & (DMG_BLAST | DMG_BLAST_SURFACE))
    {
        return true;
    }

    char className[64];

    if (inflictor > MaxClients && IsValidEntity(inflictor) && GetEntityClassname(inflictor, className, sizeof(className)))
    {
        if (StrContains(className, "grenade", false) != -1 ||
            StrContains(className, "rocket", false) != -1 ||
            StrContains(className, "rpg", false) != -1 ||
            StrContains(className, "projectile", false) != -1 ||
            StrContains(className, "c4", false) != -1 ||
            StrContains(className, "ied", false) != -1 ||
            StrContains(className, "m67", false) != -1 ||
            StrContains(className, "f1", false) != -1 ||
            StrContains(className, "rgd5", false) != -1 ||
            StrContains(className, "at4", false) != -1 ||
            StrContains(className, "m203", false) != -1 ||
            StrContains(className, "gp25", false) != -1 ||
            StrContains(className, "explosion", false) != -1)
        {
            return true;
        }
    }

    if (weapon > MaxClients && IsValidEntity(weapon) && GetEntityClassname(weapon, className, sizeof(className)))
    {
        if (StrContains(className, "rpg", false) != -1 ||
            StrContains(className, "at4", false) != -1 ||
            StrContains(className, "grenade", false) != -1 ||
            StrContains(className, "c4", false) != -1 ||
            StrContains(className, "ied", false) != -1)
        {
            return true;
        }
    }

    return false;
}

bool IsBulletDamage(int damagetype, int attacker, int inflictor, int weapon)
{
    if (damagetype & (DMG_BULLET | DMG_BUCKSHOT | DMG_ENERGYBEAM | DMG_AIRBOAT))
    {
        return true;
    }

    if (attacker > 0 && attacker <= MaxClients && IsClientInGame(attacker))
    {
        char weaponClass[64];
        int entToCheck = (weapon > MaxClients && IsValidEntity(weapon)) ? weapon : inflictor;

        if (entToCheck > MaxClients && IsValidEntity(entToCheck) && GetEntityClassname(entToCheck, weaponClass, sizeof(weaponClass)))
        {
            if (StrContains(weaponClass, "weapon_", false) != -1 || StrContains(weaponClass, "ballistic", false) != -1)
            {
                return true;
            }
        }
    }

    return false;
}

void StartBleeding(int client, int attacker, bool fromExplosive)
{
    ResetPlayerBleed(client);

    g_bBleeding[client] = true;
    g_iBleedTicks[client] = 0;

    float interval = g_cvTickInterval.FloatValue;
    DataPack pack;
    g_hBleedTimer[client] = CreateDataTimer(interval, Timer_BleedTick, pack, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
    pack.WriteCell(GetClientUserId(client));
    pack.WriteCell((attacker > 0 && attacker <= MaxClients && IsClientInGame(attacker)) ? GetClientUserId(attacker) : 0);

    ApplyBleedRedTint(client, true);

    if (fromExplosive)
    {
        PrintToChat(client, "\x04[Sangramento]\x01 Estilhacos da explosao causaram um sangramento grave!");
    }
    else
    {
        PrintToChat(client, "\x04[Sangramento]\x01 Voce esta sangrando!");
    }
}

public Action Timer_BleedTick(Handle timer, DataPack pack)
{
    pack.Reset();
    int victimUserId   = pack.ReadCell();
    int attackerUserId = pack.ReadCell();

    int client = GetClientOfUserId(victimUserId);
    if (!IsValidClient(client) || !IsPlayerAlive(client) || !g_bBleeding[client])
    {
        if (client > 0 && client <= MaxClients)
        {
            g_hBleedTimer[client] = null;
            g_bBleeding[client] = false;
        }
        return Plugin_Stop;
    }

    if (!g_cvEnabled.BoolValue || (g_cvCheckpointOnly.BoolValue && !IsCheckpointMode()))
    {
        ResetPlayerBleed(client);
        ClearScreenFade(client);
        return Plugin_Stop;
    }

    g_iBleedTicks[client]++;

    float tickDamage = g_cvTickDamage.FloatValue;
    int currentHp = GetClientHealth(client);
    bool fatal = g_cvFatalToDeath.BoolValue;

    int attacker = (attackerUserId > 0) ? GetClientOfUserId(attackerUserId) : 0;
    if (attacker <= 0 || !IsClientInGame(attacker))
    {
        attacker = 0;
    }

    if (!fatal && currentHp <= RoundToCeil(tickDamage))
    {
        if (currentHp > 1)
        {
            SetEntityHealth(client, 1);
        }
        ApplyBleedRedTint(client, false);
        ResetPlayerBleed(client);
        PrintToChat(client, "\x04[Sangramento]\x01 O sangramento diminuiu, mas voce esta gravemente ferido.");
        return Plugin_Stop;
    }

    int bleedDmgType = DMG_SLASH | DMG_PREVENT_PHYSICS_FORCE;
    SDKHooks_TakeDamage(client, client, attacker > 0 ? attacker : client, tickDamage, bleedDmgType, -1);

    if (IsClientInGame(client) && IsPlayerAlive(client))
    {
        ApplyBleedRedTint(client, false);
    }

    return Plugin_Continue;
}

void ApplyBleedRedTint(int client, bool initialHit)
{
    if (!IsValidClient(client) || !IsClientInGame(client))
    {
        return;
    }

    int maxAlpha = g_cvScreenAlpha.IntValue;
    if (maxAlpha <= 0)
    {
        return;
    }

    int hp = GetClientHealth(client);
    float hpFactor = 1.0 - (float(hp) / 100.0);
    if (hpFactor < 0.25)
    {
        hpFactor = 0.25;
    }
    if (hpFactor > 1.0)
    {
        hpFactor = 1.0;
    }

    int alpha = RoundToNearest(float(maxAlpha) * hpFactor);
    if (initialHit && alpha < maxAlpha)
    {
        alpha = maxAlpha;
    }
    if (alpha > 255)
    {
        alpha = 255;
    }

    float interval = g_cvTickInterval.FloatValue;
    int holdTime = RoundToNearest((interval * 0.85) * 1000.0);
    int fadeTime = RoundToNearest((interval * 0.35) * 1000.0);

    SendScreenFade(client, fadeTime, holdTime, 0x0008, 170, 0, 0, alpha);
}

void ClearScreenFade(int client)
{
    if (!IsValidClient(client) || !IsClientInGame(client))
    {
        return;
    }

    SendScreenFade(client, 150, 0, 0x0010, 0, 0, 0, 0);
}

void SendScreenFade(int client, int durationMs, int holdMs, int flags, int r, int g, int b, int a)
{
    BfWrite bf = view_as<BfWrite>(StartMessageOne("Fade", client, USERMSG_RELIABLE));
    if (bf != null)
    {
        bf.WriteShort(durationMs);
        bf.WriteShort(holdMs);
        bf.WriteShort(flags);
        bf.WriteByte(r);
        bf.WriteByte(g);
        bf.WriteByte(b);
        bf.WriteByte(a);
        EndMessage();
    }
}

bool IsCheckpointMode()
{
    ConVar mpGameMode = FindConVar("mp_gamemode");
    if (mpGameMode != null)
    {
        char mode[64];
        mpGameMode.GetString(mode, sizeof(mode));
        if (StrContains(mode, "checkpoint", false) != -1)
        {
            return true;
        }
    }

    char mapName[128];
    GetCurrentMap(mapName, sizeof(mapName));
    return (StrContains(mapName, "_checkpoint", false) != -1);
}

void ResetPlayerBleed(int client)
{
    if (client < 1 || client > MaxClients)
    {
        return;
    }

    g_bBleeding[client] = false;
    g_iBleedTicks[client] = 0;

    if (g_hBleedTimer[client] != null)
    {
        delete g_hBleedTimer[client];
        g_hBleedTimer[client] = null;
    }
}

stock bool IsValidClient(int client)
{
    return (client > 0 && client <= MaxClients && IsClientInGame(client));
}
