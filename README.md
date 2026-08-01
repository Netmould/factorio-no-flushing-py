# Factorio no flushing

Simple mod that disables flushing, deconstruction and mining of storage-tank entities that contain an amount of fluid past a certain threshhold. Also adds a lifetime limit of flushing or destruction of entities with less than that threshhold to prevent abuse of deleting many storage entities with a small number of fluids

Meant to preserve the integrity of mods where handling fluid byproducts is an intended challenge of the game.

 On 2.1, thanks to API updates, this also prevents bot deconstruction, and intelligently allows destruction of storage tanks if the fluid can be moved in connected tanks.


NOTE: When readding flushed fluids, the mod adds the fluid at the default fluid temperature. Therefore, you should be careful when using this mod in situations where fluids dont have the default temperature.

Note: Generative AI / LLMs were not used in any part of writing this code, 0% vibe coded