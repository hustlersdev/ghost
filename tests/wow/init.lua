-- The stand-in for the game's API that the specs load with require("wow"). World makes the shared clock,
-- guilds and network, and each client made from it runs its own copy of the addon.
return {
    World = require("wow.world"),
    Client = require("wow.client"),
    Secret = require("wow.secret"),
}
