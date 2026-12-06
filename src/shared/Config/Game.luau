--!strict
--[[
  Config/Game
  Purpose:  Game-wide switches: version number, saving on/off, Studio test flags.
  Doc:      Development guideline, section 2 (step 7: version shown in game), section 3 (Saving)
  Uses:     nothing
  Used by:  DataService, UIController, server bootstrap
]]

return {
	GAME_VERSION = "0.1.0-graybox",

	-- Prototype stage A has "no saving". DataService still runs, but on ProfileStore's
	-- in-memory Mock store until this is true. Flip it when you start version 1 work,
	-- and test saving in a PUBLISHED place with Studio API access on (section 3, rule 5).
	SAVING_ENABLED = false,
	PROFILE_STORE_NAME = "PlayerData_v1",

	-- Runs the loot-roll and price-formula checks (section 15.2) when you press Play in Studio.
	RUN_TESTS_IN_STUDIO = true,

	-- 3D models (src/shared/Models). MODEL_VIEWS swaps the graybox boxes on lifts, piles and
	-- wrecks for the real models; USE_MESHES prefers the Blender meshes (loaded from
	-- assets/mesh_manifest.json) over the part-built versions; SHOW_MODEL_GALLERY builds every
	-- model in a showroom south of the map when you press Play in Studio (Workspace/ModelGallery).
	MODEL_VIEWS = true,
	USE_MESHES = true,
	SHOW_MODEL_GALLERY = true,
}
