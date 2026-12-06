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

	-- Live saving (section 3). true = ProfileStore saves to the DataStore named below, with
	-- session locking. false = ProfileStore's in-memory Mock store (nothing saved).
	-- Test saving in a PUBLISHED place with Studio API access on (section 3, rule 5); see
	-- docs/LIVE_SAVING_AND_ANALYTICS.md. Never rename PROFILE_STORE_NAME after launch: a new
	-- name is a new, empty store and every player would start over.
	SAVING_ENABLED = true,
	PROFILE_STORE_NAME = "PlayerData_v1",
	-- true = Studio play tests use the Mock store even with API access on, so test sessions never
	-- touch real saves. Leave false while you test live saving itself.
	USE_MOCK_STORE_IN_STUDIO = false,
	-- Seconds to keep trying to load a profile (DataStores down, or another server still holds
	-- the session lock) before showing "couldn't load" and kicking. Nothing is lost on a kick.
	DATA_LOAD_TIMEOUT = 45,
	DATA_FAIL_KICK_DELAY = 4,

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
