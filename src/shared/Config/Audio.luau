--!strict
--[[
  Config/Audio
  Purpose:  Every sound and music track in the game, by slot name. Code plays slots
            (SoundController.Play("Sell")), never raw ids, so swapping a sound is a one-line change.
  Doc:      Development guideline, section 11.2 (Sound list), 11.1 (rarity reveal sounds)
  Uses:     nothing
  Used by:  SoundController, tools/studio/find_audio.luau
  Rules:    Only audio we have rights to: Roblox's Creator Store audio library (free-to-use,
            licensed tracks and effects), sounds that ship inside the Roblox client
            (rbxasset://sounds/...), or audio we upload ourselves. Never upload copyrighted songs.
  Filling:  Slots without a Creator Store id use the built-in client sound in Fallback (or stay
            silent). To pick library sounds, run tools/studio/find_audio.luau in Studio's command
            bar: it searches the library with each slot's Search words and prints lines to paste
            into Id below.
]]

export type Slot = {
	Id: string?, -- "rbxassetid://<n>" from the Creator Store audio library
	Fallback: string?, -- built-in client sound, used when Id is nil
	Volume: number,
	Pitch: number?, -- PlaybackSpeed
	Jitter: number?, -- random +- PlaybackSpeed so repeats don't sound identical
	Looped: boolean?,
	Group: string, -- "Sfx" | "Music" | "Ambience"
	Search: string, -- keywords for tools/studio/find_audio.luau
	Source: string, -- where the id came from, for the asset list
}

-- Built-in sounds that ship with every Roblox client (content/sounds).
local BUILTIN = {
	Click = "rbxasset://sounds/clickfast.wav",
	Swoosh = "rbxasset://sounds/swoosh.wav",
	Ping = "rbxasset://sounds/electronicpingshort.wav",
	Hit = "rbxasset://sounds/hit.wav",
	Collide = "rbxasset://sounds/collide.wav",
	Snap = "rbxasset://sounds/snap.mp3",
	Splash = "rbxasset://sounds/impact_water.mp3",
}

local DOCS = "Roblox Creator Store, used in Roblox's official audio tutorials"
local BUILT_IN = "Built into the Roblox client"
local TODO = "Fallback until a library id is picked (find_audio.luau)"

-- stylua: ignore
local Slots: { [string]: Slot } = {
	-- UI (section 11.2: soft click / swoosh / reverse swoosh)
	UiClick       = { Fallback = BUILTIN.Click,  Volume = 0.35, Jitter = 0.04, Group = "Sfx", Search = "ui click soft button", Source = BUILT_IN },
	UiOpen        = { Fallback = BUILTIN.Swoosh, Volume = 0.25, Pitch = 1.15, Group = "Sfx", Search = "ui whoosh open menu", Source = BUILT_IN },
	UiClose       = { Fallback = BUILTIN.Swoosh, Volume = 0.2, Pitch = 0.85, Group = "Sfx", Search = "ui whoosh close menu", Source = BUILT_IN },
	UiError       = { Fallback = BUILTIN.Hit,    Volume = 0.3, Pitch = 0.7, Group = "Sfx", Search = "ui error buzz", Source = BUILT_IN },
	Toast         = { Fallback = BUILTIN.Ping,   Volume = 0.2, Pitch = 1.2, Group = "Sfx", Search = "notification pop", Source = BUILT_IN },
	Jingle        = { Id = "rbxassetid://3422389728", Volume = 0.45, Group = "Sfx", Search = "retro jingle success", Source = DOCS .. " (retro jingle, 2D audio tutorial)" },

	-- Scavenging (section 11.1 / 11.2)
	Rummage       = { Fallback = BUILTIN.Collide, Volume = 0.35, Jitter = 0.12, Looped = true, Group = "Sfx", Search = "metal rummage junk scrap loop", Source = TODO },
	Reveal1       = { Fallback = BUILTIN.Hit,     Volume = 0.5, Pitch = 0.75, Group = "Sfx", Search = "metal clank dull", Source = TODO }, -- Rusty: dull clank
	Reveal2       = { Fallback = BUILTIN.Ping,    Volume = 0.35, Pitch = 1.0, Group = "Sfx", Search = "small chime", Source = TODO }, -- Used: clank + small chime
	Reveal3       = { Fallback = BUILTIN.Ping,    Volume = 0.45, Pitch = 1.25, Group = "Sfx", Search = "rising chime two note", Source = TODO }, -- Good: rising chime
	Reveal4       = { Id = "rbxassetid://3422389728", Volume = 0.5, Pitch = 1.1, Group = "Sfx", Search = "magic shimmer sparkle", Source = DOCS }, -- Mint: shimmer
	Reveal5       = { Id = "rbxassetid://1846248593", Volume = 0.6, Group = "Sfx", Search = "choir hit epic reveal", Source = DOCS .. " (celebratory track, 3D audio tutorial)" }, -- Legendary

	-- Garage
	Fit           = { Fallback = BUILTIN.Snap,    Volume = 0.5, Jitter = 0.05, Group = "Sfx", Search = "ratchet wrench bolt", Source = TODO },
	Remove        = { Fallback = BUILTIN.Snap,    Volume = 0.4, Pitch = 0.8, Group = "Sfx", Search = "metal unscrew", Source = TODO },
	Repair        = { Fallback = BUILTIN.Collide, Volume = 0.45, Pitch = 1.3, Group = "Sfx", Search = "hammer anvil repair", Source = TODO },
	Scrap         = { Fallback = BUILTIN.Collide, Volume = 0.45, Pitch = 0.8, Group = "Sfx", Search = "metal crush scrap", Source = TODO },
	Paint         = { Fallback = BUILTIN.Splash,  Volume = 0.4, Pitch = 1.4, Group = "Sfx", Search = "spray paint can", Source = TODO },
	Sell          = { Id = "rbxassetid://127645268874265", Volume = 0.6, Group = "Sfx", Search = "cash register coins", Source = DOCS .. " (currency purchase sound)" },
	CashTick      = { Fallback = BUILTIN.Click,   Volume = 0.15, Pitch = 1.6, Group = "Sfx", Search = "coin tick", Source = BUILT_IN },
	Upgrade       = { Id = "rbxassetid://5930776613", Volume = 0.5, Group = "Sfx", Search = "power up fanfare", Source = DOCS .. " (sliding metal gate, 3D audio tutorial)" },
	Celebrate     = { Id = "rbxassetid://1846248593", Volume = 0.5, Group = "Sfx", Search = "fanfare celebration short", Source = DOCS .. " (celebratory track)" },

	-- Driving and towing
	Engine        = { Volume = 0.4, Looped = true, Group = "Sfx", Search = "car engine idle loop", Source = TODO }, -- silent until a library loop is picked
	Hitch         = { Id = "rbxassetid://5930776613", Volume = 0.5, Pitch = 1.3, Group = "Sfx", Search = "chain hook metal clank", Source = DOCS .. " (sliding metal gate)" },
	DragBeep      = { Fallback = BUILTIN.Ping,    Volume = 0.45, Pitch = 0.9, Group = "Sfx", Search = "race start beep", Source = BUILT_IN },
	DragGo        = { Fallback = BUILTIN.Ping,    Volume = 0.6, Pitch = 1.5, Group = "Sfx", Search = "race start go beep high", Source = BUILT_IN },
	HaulAlert     = { Fallback = BUILTIN.Ping,    Volume = 0.4, Pitch = 0.6, Group = "Sfx", Search = "truck horn", Source = TODO },

	-- Horns: cosmetic items sold by the shop (ShopController / its server side reads these slots).
	-- No id yet = the shop hides the item. Pick ids with tools/studio/find_audio.luau.
	HornClassic   = { Volume = 0.6, Group = "Sfx", Search = "car horn honk", Source = TODO },
	HornTruck     = { Volume = 0.6, Group = "Sfx", Search = "truck air horn", Source = TODO },
	HornToy       = { Volume = 0.5, Group = "Sfx", Search = "clown horn squeeze bike", Source = TODO },
	HornRetro     = { Volume = 0.6, Group = "Sfx", Search = "old car horn ahooga", Source = TODO },

	-- Ambience (section 11.2: scrapyard crane, crows, wind; garage radio, fluorescent hum)
	Wind          = { Volume = 0.25, Looped = true, Group = "Ambience", Search = "wind ambience loop outdoor", Source = TODO },
	Crows         = { Volume = 0.3, Jitter = 0.1, Group = "Ambience", Search = "crow caw", Source = TODO },
	Crane         = { Volume = 0.25, Jitter = 0.08, Group = "Ambience", Search = "crane machinery distant metal", Source = TODO },
	GarageHum     = { Volume = 0.15, Looped = true, Group = "Ambience", Search = "fluorescent light hum", Source = TODO },

	-- Music (section 11.2: relaxed loops, ducks under big moments)
	MusicMain     = { Id = "rbxassetid://1841461968", Volume = 0.22, Looped = true, Group = "Music", Search = "lofi chill garage loop", Source = DOCS .. " (upbeat looping track, 2D audio tutorial)" },
}

return {
	Slots = Slots,
	-- Default volumes per group (the Settings panel changes these for the session)
	GroupVolume = { Sfx = 1, Music = 0.6, Ambience = 0.8 },
	DUCK_VOLUME = 0.25, -- music multiplier during big moments
	DUCK_SECONDS = 2.5,
}
