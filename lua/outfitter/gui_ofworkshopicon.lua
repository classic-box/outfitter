local tag = "outfitter"

module(tag, package.seeall)

local Panel = {}

function Panel:Init()
	self:SetTall(128)
	self:SetWide(128)
end

-- Adapted from https://github.com/robotboy655/gmod-lua-menu/blob/master/lua/menu/custom/addons.lua

local preview_info = {}

function Panel:SetAddon(data)
	self.Addon = data

	if preview_info[data.wsid] then
		self.AdditionalData = preview_info[data.wsid]

		return
	end

	steamworks.FileInfo(tostring(data.wsid), function(result)
		if not result or not result.previewid then
			return
		end

		preview_info[data.wsid] = result

		if not file.Exists("cache/workshop/" .. result.previewid .. ".cache", "GAME") then
			steamworks.Download(result.previewid, false, function() end)
		end

		if not IsValid(self) then
			return
		end

		self.AdditionalData = result
	end)
end

local missing_mat = Material("../html/img/addonpreview.png", "nocull smooth")
local background = Color(0, 0, 0, 255)
local caption = Color(0, 0, 0, 180)
local last_build = 0
local image_cache = {}

function Panel:Paint(w, h)
	if self.AdditionalData and image_cache[self.AdditionalData.previewid] then
		self.Image = image_cache[self.AdditionalData.previewid]
	end

	if
		not self.Image
		and self.AdditionalData
		and file.Exists("cache/workshop/" .. self.AdditionalData.previewid .. ".cache", "GAME")
		and CurTime() - last_build > 0.1
	then
		self.Image = AddonMaterial("cache/workshop/" .. self.AdditionalData.previewid .. ".cache")
		image_cache[self.AdditionalData.previewid] = self.Image
		last_build = CurTime()
		self.errcheck = false
		self.errored = false
	end

	draw.RoundedBox(4, 0, 0, w, h, background)

	if not self.errcheck then
		self.errcheck = true

		if self.Image and self.Image:IsError() then
			self.errored = true
		end
	end

	if self.Image and not self.errored then
		surface.SetMaterial(self.Image)
	else
		surface.SetMaterial(missing_mat)
	end

	local image_size = self:GetTall() - 10
	surface.SetDrawColor(color_white)
	surface.DrawTexturedRect(5, 5, image_size, image_size)

	if self.Addon and self.Hovered then
		draw.RoundedBox(0, 5, h - 25, w - 10, 15, caption)
		draw.SimpleText(self.Addon.title, "Default", 8, h - 24, color_white)
	end
end

vgui.Register("DOWorkshopIcon", Panel, "Panel")
