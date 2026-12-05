-- SPDX-License-Identifier: AGPL-3.0-only
local Dora = require("Dora")
local width, height = 1280, 720

local unsupported = Dora.GodotNode.getUnsupportedReason()
assert(unsupported == "", unsupported)
assert(Dora.Content:exist("game.pck"), "game.pck is missing. See README.md for the Godot PCK export steps.")

local game = assert(Dora.GodotNode("game.pck", "", width, height, 3), "GodotNode could not open game.pck")
game:addTo(Dora.Director.ui)

local ready = false
game:schedule(function()
	local viewport = Dora.View.size
	local scale = math.min(viewport.width / width, viewport.height / height)
	game.scaleX, game.scaleY = scale, scale
	local runtime_error = game.lastError
	if runtime_error == "Godot project requested quit" then
		-- In development mode Dora handles Shutdown through the IDE's Stop path.
		Dora.App:shutdown()
		if Dora.App.devMode and Dora.App.webIDEEnabled then
			Dora.emit("AppWebView", "/ide/show", true)
		end
		return true
	end
	if runtime_error ~= "" then
		error("Living Water Siege failed: " .. runtime_error)
	end
	if game.running and not ready then
		ready = true
		print("Living Water Siege running inside Dora")
	end
	return false
end)
return game
