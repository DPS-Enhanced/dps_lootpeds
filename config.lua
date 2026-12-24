Config = {
    -- Reach in metres, time to rob and time between robberies in seconds
    Distance = 3.0,
    Duration = 16,
    Cooldown = 30,

    -- Police
    MinPolice = 0,
    PoliceCanRob = false,
    AlertChance = 60,

    -- Payout as the money item
    Cash = { min = 10, max = 100 },

    -- How a ped takes it, as weights
    Reactions = { surrender = 85, flee = 12, fight = 3 },
    FightWeapons = { 'WEAPON_KNIFE', 'WEAPON_BAT' },
}
