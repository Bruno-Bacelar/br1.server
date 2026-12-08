#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>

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

float g_plyrGrenScreamCoolDown[MAXPLAYERS + 1];
float g_plyrFireScreamCoolDown[MAXPLAYERS + 1];
float g_plyrGasScreamCoolDown[MAXPLAYERS + 1];
float g_plyrBotGrenScreamCoolDown[MAXPLAYERS + 1];
float g_plyrBurnScreamCoolDown[MAXPLAYERS + 1];

ConVar g_cvEnabled;
ConVar g_cvAllowBots;
ConVar g_cvTeamCheck;
ConVar g_cvDebug;

ConVar g_cvGrenCooldown;
ConVar g_cvFireCooldown;
ConVar g_cvGasCooldown;
ConVar g_cvBotGrenCooldown;
ConVar g_cvBurnCooldown;

ConVar g_cvGrenDistance;
ConVar g_cvFireDistance;
ConVar g_cvGasDistance;
ConVar g_cvBotGrenDistance;
ConVar g_cvBurnDistance;

public Plugin myinfo =
{
    name        = "[INS] Yells Grenade",
    author      = "",
    description = "Yells at nearby Grenades, Molotov and Gas",
    version     = "4.0",
    url         = ""
};

public void OnPluginStart()
{
    g_cvEnabled         = CreateConVar("sm_yell_enabled", "1", "Ativa ou desativa o plugin (0 = desativado, 1 = ativado).", _, true, 0.0, true, 1.0);
    g_cvAllowBots       = CreateConVar("sm_yell_bots_enabled", "1", "Permite que bots reproduzam gritos de alerta (0 = nao, 1 = sim).", _, true, 0.0, true, 1.0);
    g_cvTeamCheck       = CreateConVar("sm_yell_team_check", "1", "Exige time especifico do dono da granada (0 = nao, 1 = sim).", _, true, 0.0, true, 1.0);
    g_cvDebug           = CreateConVar("sm_yell_debug", "0", "Mostra mensagens de diagnostico no console do servidor (0 = nao, 1 = sim).", _, true, 0.0, true, 1.0);

    g_cvGrenCooldown    = CreateConVar("sm_yell_grenade_cooldown", "5.0", "Tempo (em segundos) entre gritos de granada.", _, true, 0.5);
    g_cvFireCooldown    = CreateConVar("sm_yell_fire_cooldown", "17.0", "Tempo (em segundos) entre gritos de molotov/incendiaria.", _, true, 0.5);
    g_cvGasCooldown     = CreateConVar("sm_yell_gas_cooldown", "3.0", "Tempo (em segundos) entre gritos de gas.", _, true, 0.5);
    g_cvBotGrenCooldown = CreateConVar("sm_yell_botgrenade_cooldown", "5.0", "Tempo (em segundos) entre gritos de granada para o time 3.", _, true, 0.5);
    g_cvBurnCooldown    = CreateConVar("sm_yell_burn_cooldown", "2.0", "Tempo (em segundos) entre gritos ao pegar fogo.", _, true, 0.5);

    g_cvGrenDistance    = CreateConVar("sm_yell_grenade_distance", "370.0", "Distancia maxima para gritar por granada.", _, true, 1.0);
    g_cvFireDistance    = CreateConVar("sm_yell_fire_distance", "290.0", "Distancia maxima para gritar por molotov/incendiaria.", _, true, 1.0);
    g_cvGasDistance     = CreateConVar("sm_yell_gas_distance", "350.0", "Distancia maxima para gritar por gas.", _, true, 1.0);
    g_cvBotGrenDistance = CreateConVar("sm_yell_botgrenade_distance", "340.0", "Distancia maxima para gritos de granada no time 3.", _, true, 1.0);
    g_cvBurnDistance    = CreateConVar("sm_yell_burn_distance", "10.0", "Distancia maxima para gritar ao pegar fogo.", _, true, 1.0);

    AutoExecConfig(true, "ins_yells_grenade");
}

void PrecacheSoundList(char[][] list, int count)
{
    for (int i = 0; i < count; i++)
    {
        if (!PrecacheSound(list[i], true) && g_cvDebug.BoolValue)
        {
            PrintToServer("[YellGrenade][DEBUG] Falha no PrecacheSound: %s", list[i]);
        }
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

public void OnClientDisconnect(int client)
{
    ResetClientCooldowns(client);
}

void ResetClientCooldowns(int client)
{
    g_plyrFireScreamCoolDown[client]    = -999.0;
    g_plyrGrenScreamCoolDown[client]    = -999.0;
    g_plyrGasScreamCoolDown[client]     = -999.0;
    g_plyrBurnScreamCoolDown[client]    = -999.0;
    g_plyrBotGrenScreamCoolDown[client] = -999.0;
}

public void OnEntityCreated(int entity, const char[] classname)
{
    if (!g_cvEnabled.BoolValue || entity <= 0 || entity > GetMaxEntities())
        return;

    if (StrEqual(classname, "grenade_m67") || StrEqual(classname, "grenade_f1"))
    {
        int entRef = EntIndexToEntRef(entity);
        CreateTimer(0.5, GrenadeScreamCheckTimer, entRef, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);

        if (g_cvAllowBots.BoolValue)
            CreateTimer(0.5, BotGrenadeScreamCheckTimer, entRef, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
    }
    else if (StrEqual(classname, "grenade_molotov") || StrEqual(classname, "grenade_anm14"))
    {
        int entRef = EntIndexToEntRef(entity);
        CreateTimer(0.2, FireScreamCheckTimer, entRef, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
    }
    else if (StrEqual(classname, "grenade_riotgas"))
    {
        int entRef = EntIndexToEntRef(entity);
        CreateTimer(1.5, GasScreamCheckTimer, entRef, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
    }
    else if (StrEqual(classname, "entityflame"))
    {
        int entRef = EntIndexToEntRef(entity);
        CreateTimer(0.5, BurnScreamCheckTimer, entRef, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
    }
}

int GetRequiredOwnerTeam(int defaultTeam)
{
    return g_cvTeamCheck.BoolValue ? defaultTeam : 0;
}

public Action FireScreamCheckTimer(Handle timer, any entRef)
{
    int entity = EntRefToEntIndex(entRef);
    if (entity == INVALID_ENT_REFERENCE)
        return Plugin_Stop;

    CheckProximityAndYell(entity, GetRequiredOwnerTeam(3), 2, g_cvFireDistance.FloatValue, g_cvFireCooldown.FloatValue, g_plyrFireScreamCoolDown, 1);
    return Plugin_Continue;
}

public Action GrenadeScreamCheckTimer(Handle timer, any entRef)
{
    int entity = EntRefToEntIndex(entRef);
    if (entity == INVALID_ENT_REFERENCE)
        return Plugin_Stop;

    CheckProximityAndYell(entity, GetRequiredOwnerTeam(3), 2, g_cvGrenDistance.FloatValue, g_cvGrenCooldown.FloatValue, g_plyrGrenScreamCoolDown, 2);
    return Plugin_Continue;
}

public Action GasScreamCheckTimer(Handle timer, any entRef)
{
    int entity = EntRefToEntIndex(entRef);
    if (entity == INVALID_ENT_REFERENCE)
        return Plugin_Stop;

    CheckProximityAndYell(entity, GetRequiredOwnerTeam(3), 2, g_cvGasDistance.FloatValue, g_cvGasCooldown.FloatValue, g_plyrGasScreamCoolDown, 3);
    return Plugin_Continue;
}

public Action BotGrenadeScreamCheckTimer(Handle timer, any entRef)
{
    int entity = EntRefToEntIndex(entRef);
    if (entity == INVALID_ENT_REFERENCE)
        return Plugin_Stop;

    CheckProximityAndYell(entity, GetRequiredOwnerTeam(2), 3, g_cvBotGrenDistance.FloatValue, g_cvBotGrenCooldown.FloatValue, g_plyrBotGrenScreamCoolDown, 4);
    return Plugin_Continue;
}

public Action BurnScreamCheckTimer(Handle timer, any entRef)
{
    int entity = EntRefToEntIndex(entRef);
    if (entity == INVALID_ENT_REFERENCE)
        return Plugin_Stop;

    CheckProximityAndYell(entity, 0, 2, g_cvBurnDistance.FloatValue, g_cvBurnCooldown.FloatValue, g_plyrBurnScreamCoolDown, 5);
    return Plugin_Continue;
}

void CheckProximityAndYell(int entity, int requiredOwnerTeam, int targetTeam, float maxDist, float cooldown, float[] cooldownArray, int screamType)
{
    if (!g_cvEnabled.BoolValue || !HasEntProp(entity, Prop_Send, "m_vecOrigin"))
        return;

    float fEntOrigin[3];
    GetEntPropVector(entity, Prop_Send, "m_vecOrigin", fEntOrigin);

    if (requiredOwnerTeam != 0)
    {
        if (!HasEntProp(entity, Prop_Send, "m_hOwnerEntity"))
            return;

        int owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
        if (owner <= 0 || owner > MaxClients || !IsClientInGame(owner))
            return;

        int ownerTeam = GetClientTeam(owner);
        if (ownerTeam != requiredOwnerTeam)
        {
            if (g_cvDebug.BoolValue)
                PrintToServer("[YellGrenade][DEBUG] Tipo %d ignorado: owner %N esta no time %d (esperado %d)", screamType, owner, ownerTeam, requiredOwnerTeam);
            return;
        }
    }

    bool allowBots = g_cvAllowBots.BoolValue;
    float fPlayerOrigin[3];
    float now = GetGameTime();

    for (int client = 1; client <= MaxClients; client++)
    {
        if (!IsClientInGame(client) || !IsPlayerAlive(client))
            continue;
        if (!allowBots && IsFakeClient(client))
            continue;
        if (GetClientTeam(client) != targetTeam)
            continue;
        if ((now - cooldownArray[client]) < cooldown)
            continue;

        GetClientAbsOrigin(client, fPlayerOrigin);
        if (GetVectorDistance(fPlayerOrigin, fEntOrigin) <= maxDist)
        {
            TriggerScream(client, screamType);
            cooldownArray[client] = now;
        }
    }
}

void PlayRandomSound(int client, char[][] list, int count, int screamType)
{
    int idx = GetRandomInt(0, count - 1);
    EmitSoundToAll(list[idx], client, SNDCHAN_VOICE, SNDLEVEL_GUNFIRE, SND_NOFLAGS, SNDVOL_NORMAL, SNDPITCH_NORMAL);

    if (g_cvDebug.BoolValue)
        PrintToServer("[YellGrenade][DEBUG] Tocando som tipo %d para %N: %s", screamType, client, list[idx]);
}

void TriggerScream(int client, int screamType)
{
    switch (screamType)
    {
        case 1: PlayRandomSound(client, g_sFireSounds, sizeof(g_sFireSounds), screamType);
        case 2: PlayRandomSound(client, g_sGrenadeSounds, sizeof(g_sGrenadeSounds), screamType);
        case 3: PlayRandomSound(client, g_sGasSounds, sizeof(g_sGasSounds), screamType);
        case 4: PlayRandomSound(client, g_sBotGrenadeSounds, sizeof(g_sBotGrenadeSounds), screamType);
        case 5: PlayRandomSound(client, g_sBurnSounds, sizeof(g_sBurnSounds), screamType);
    }
}
