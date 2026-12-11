--!strict
-- library.lua: single-file UI library.
-- Re-executing destroys the previous window and runs the newest one.

--==============================================================================
-- LIBRARY
--==============================================================================

type Tab = {
	Name: string,
	Icon: ImageLabel?,
	Glow: ImageLabel?,
	TextGlow: UIStroke,
	TextSheen: UIGradient,
	Index: number,
	Button: TextButton,
	Label: TextLabel,
	Page: CanvasGroup,
	Container: ScrollingFrame,
	Columns: { [string]: Frame },
	Groupboxes: { Groupbox },
}

type Groupbox = {
	Name: string,
	Frame: Frame,
	Body: Frame,
	Elements: number,
}

type Toggle = {
	Value: boolean,
	Set: (self: Toggle, Value: boolean) -> (),
	Callback: (Value: boolean) -> ()?,
}

local Library = {}
Library.__index = Library

do
	local Env = (getgenv and getgenv()) or _G
	local EnvKey = "__LibraryUI"

	local Players = game:GetService("Players")
	local UserInputService = game:GetService("UserInputService")
	local TweenService = game:GetService("TweenService")
	local HttpService = game:GetService("HttpService")

	local FontFamily = "rbxasset://fonts/families/GothamSSm.json"
	local Fonts = {
		Regular = Font.new(FontFamily, Enum.FontWeight.Regular),
		Medium = Font.new(FontFamily, Enum.FontWeight.Medium),
		Bold = Font.new(FontFamily, Enum.FontWeight.Bold),
	}

	local Colors = {
		Window = Color3.fromRGB(24, 24, 27),
		Panel = Color3.fromRGB(37, 37, 41),
		Selected = Color3.fromRGB(50, 50, 55),
		Groupbox = Color3.fromRGB(44, 44, 49),
		Text = Color3.fromRGB(235, 235, 240),
		SubText = Color3.fromRGB(140, 140, 150),
		Accent = Color3.fromRGB(235, 235, 240),
	}

	local Layout = {
		Size = Vector2.new(600, 430),
		Radius = 8,
		PanelRadius = 6,
		TabRadius = 5,
		Gap = 8,
		TopBarHeight = 36,
		SidebarWidth = 140,
		SidebarPadding = 6,
		TabHeight = 30,
		TabSpacing = 4,
	}

	local JellyPop = TweenInfo.new(0.5, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out)
	local FastTween = TweenInfo.new(0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	local ResizeTween = TweenInfo.new(0.5, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut)
	local SlideTween = TweenInfo.new(0.32, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

	-- workspace folders + downloaded assets (cached on disk after the first run)
	local Folder = "spectralscripts"
	local AssetFolder = Folder .. "/assets"
	local GameFolder = Folder .. "/games"
	local AssetBase = "https://raw.githubusercontent.com/krispykills1914-sketch/spectralassets/main/assets/"

	-- every image lives in the repo's assets/ folder; downloaded once into AssetFolder
	local Assets: { [string]: string } = {
		SpectralLogo = "logo_white.png",
		Gear = "gear.png",
		Checker = "checker.png",
		TabIconLegit = "tab_legit_v2.png",
		TabIconLegitGlow = "tab_legit_glow.png",
		TabIconRage = "tab_rage_v2.png",
		TabIconRageGlow = "tab_rage_glow.png",
		TabIconPlayers = "tab_players_v2.png",
		TabIconPlayersGlow = "tab_players_glow.png",
		TabIconWorld = "tab_world_v2.png",
		TabIconWorldGlow = "tab_world_glow.png",
		TabIconMisc = "tab_misc_v2.png",
		TabIconMiscGlow = "tab_misc_glow.png",
		TabIconSkins = "tab_skins_v4.png",
		TabIconSkinsGlow = "tab_skins_glow_v4.png",
		TabIconSettings = "tab_settings_v2.png",
		TabIconSettingsGlow = "tab_settings_glow.png",
		Keyboard = "keyboard_v2.png",
		Chevron = "chevron.png",
		HeaderPattern = "pattern_stripes.png",
	}

	local function EnsureFolder(Path: string)
		if makefolder and isfolder and not isfolder(Path) then
			makefolder(Path)
		end
	end

	EnsureFolder(Folder)
	EnsureFolder(AssetFolder)
	EnsureFolder(GameFolder)

	local function GetAsset(Name: string): string?
		local File = Assets[Name]
		if not File or not (writefile and isfile and getcustomasset) then
			return nil
		end

		local Path = AssetFolder .. "/" .. File
		if not isfile(Path) then
			local Ok, Result = pcall(game.HttpGet, game, AssetBase .. File)
			if not Ok or type(Result) ~= "string" or #Result == 0 or Result:sub(2, 4) ~= "PNG" then
				return nil
			end
			writefile(Path, Result)
		end

		local Ok, Asset = pcall(getcustomasset, Path)
		return if Ok then Asset else nil
	end

	local function GetGuiParent(): Instance
		if gethui then
			return gethui()
		end
		local Ok, CoreGui = pcall(game.GetService, game, "CoreGui")
		if Ok and CoreGui then
			return CoreGui
		end
		return Players.LocalPlayer:WaitForChild("PlayerGui")
	end

	-- only one settings popup is open at a time; Close is set while one is open
	local ActivePopup: { Close: (() -> ())? } = { Close = nil }

	-- the open dropdown list (if any); popups treat clicks inside it as "inside"
	local ActiveList: { Close: (() -> ())?, Frame: GuiObject? } = { Close = nil, Frame = nil }

	-- the window being built; elements register long-lived connections on it
	local Current: { Window: any } = { Window = nil }

	-- config flags: every element registers a key with Save/Load so configs can
	-- serialise the whole menu. Key = "<groupbox>.<element>" (made unique if needed)
	local function Register(Owner: any, Name: string, Save: () -> any, Load: (any) -> ())
		local Window = Current.Window
		if not Window or (Owner and Owner.NoSave) then
			return
		end
		local Base = (if Owner and Owner.Name then Owner.Name .. "." else "") .. Name
		local Key, Count = Base, 1
		while Window.Flags[Key] do
			Count += 1
			Key = Base .. " " .. Count
		end
		Window.Flags[Key] = { Save = Save, Load = Load }
	end

	local function TrackConnection(Connection: RBXScriptConnection)
		if Current.Window then
			table.insert(Current.Window.Connections, Connection)
		end
	end

	local function Make(ClassName: string, Props: { [string]: any }): any
		local Object = Instance.new(ClassName)
		for Key, Value in Props do
			if Key ~= "Parent" then
				(Object :: any)[Key] = Value
			end
		end
		if Props.Parent then
			Object.Parent = Props.Parent
		end
		return Object
	end

	local function Tween(Object: Instance, Info: TweenInfo, Goal: { [string]: any })
		TweenService:Create(Object, Info, Goal):Play()
	end

	-- faint top-lit outline used by every panel
	-- soft glossy glare over the top half of a pill/element
	local function Glare(Parent: GuiObject, Strength: number?, Radius: UDim?): Frame
		local Base = Strength or 0.7
		local Object: Frame = Make("Frame", {
			Name = "Glare",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderSizePixel = 0,
			ZIndex = 2,
			Parent = Parent,
		})
		Make("UICorner", { CornerRadius = Radius or UDim.new(1, 0), Parent = Object })
		Make("UIGradient", {
			Rotation = 90,
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, Base),
				NumberSequenceKeypoint.new(0.5, 0.94),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Parent = Object,
		})
		return Object
	end

	local function EdgeHighlight(Parent: GuiObject, Transparency: number): UIStroke
		local Stroke = Make("UIStroke", {
			Color = Color3.new(1, 1, 1),
			Transparency = Transparency,
			Thickness = 1,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			Parent = Parent,
		})
		Make("UIGradient", {
			Rotation = 90,
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(1, 0.6),
			}),
			Parent = Stroke,
		})
		return Stroke
	end

	-- shared "container" look: rounded, soft top sheen, edge highlight
	local function PanelStyle(Object: GuiObject, Radius: number)
		Make("UICorner", { CornerRadius = UDim.new(0, Radius), Parent = Object })
		Make("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(225, 225, 230)),
			Parent = Object,
		})
		EdgeHighlight(Object, 0.92)
	end

	-- text that scrolls left when it overflows, then fades back to the start
	local function ScrollingText(Parent: Instance, Props: { [string]: any }): TextLabel
		local Clip: Frame = Make("Frame", {
			Name = Props.Name,
			Position = Props.Position,
			Size = Props.Size,
			BackgroundTransparency = 1,
			ClipsDescendants = true,
			Parent = Parent,
		})

		local Label: TextLabel = Make("TextLabel", {
			Name = "Label",
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			FontFace = Props.FontFace,
			Text = Props.Text,
			TextSize = Props.TextSize,
			TextColor3 = Props.TextColor3,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = Clip,
		})

		task.spawn(function()
			local Speed = 30 -- pixels per second
			local FadeInfo = TweenInfo.new(0.35, Enum.EasingStyle.Sine)

			while Clip.Parent do
				task.wait(2)
				local Overflow = Label.TextBounds.X - Clip.AbsoluteSize.X
				if Overflow > 0 and Clip.Parent then
					Label.Size = UDim2.new(0, Label.TextBounds.X, 1, 0)

					local Scroll = TweenService:Create(Label, TweenInfo.new(Overflow / Speed, Enum.EasingStyle.Linear), {
						Position = UDim2.fromOffset(-Overflow, 0),
					})
					Scroll:Play()
					Scroll.Completed:Wait()
					task.wait(1)

					local FadeOut = TweenService:Create(Label, FadeInfo, { TextTransparency = 1 })
					FadeOut:Play()
					FadeOut.Completed:Wait()

					Label.Position = UDim2.new()
					Tween(Label, FadeInfo, { TextTransparency = 0 })
				end
			end
		end)

		return Label
	end

	-- chrome card: rounded, brighter edge, brushed sheen with a highlight band that slowly sweeps across
	local function ChromeCard(Name: string, Parent: Instance, Props: { [string]: any }): Frame
		local Card: Frame = Make("Frame", {
			Name = Name,
			AnchorPoint = Props.AnchorPoint or Vector2.zero,
			Position = Props.Position,
			Size = Props.Size,
			BackgroundColor3 = Colors.Selected,
			BorderSizePixel = 0,
			Parent = Parent,
		})
		Make("UICorner", { CornerRadius = UDim.new(0, Layout.TabRadius), Parent = Card })
		EdgeHighlight(Card, 0.88)

		local Base = Color3.fromRGB(205, 205, 212)
		local Sheen: UIGradient = Make("UIGradient", {
			Rotation = 20,
			Offset = Vector2.new(-1, 0),
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Base),
				ColorSequenceKeypoint.new(0.35, Base),
				ColorSequenceKeypoint.new(0.5, Color3.fromRGB(250, 250, 255)),
				ColorSequenceKeypoint.new(0.65, Base),
				ColorSequenceKeypoint.new(1, Base),
			}),
			Parent = Card,
		})

		task.spawn(function()
			local SweepInfo = TweenInfo.new(3.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
			while Sheen.Parent do
				Sheen.Offset = Vector2.new(-1, 0)
				local Sweep = TweenService:Create(Sheen, SweepInfo, { Offset = Vector2.new(1, 0) })
				Sweep:Play()
				Sweep.Completed:Wait()
				task.wait(2.5)
			end
		end)

		return Card
	end

	local function Panel(Name: string, Parent: Instance, Position: UDim2, Size: UDim2): Frame
		local Object: Frame = Make("Frame", {
			Name = Name,
			Position = Position,
			Size = Size,
			BackgroundColor3 = Colors.Panel,
			BorderSizePixel = 0,
			ClipsDescendants = true,
			Parent = Parent,
		})
		PanelStyle(Object, Layout.PanelRadius)
		return Object
	end


	function Library.new(Title: string)
		-- tear down any previous run
		local Previous = Env[EnvKey]
		if Previous and Previous.Destroy then
			pcall(Previous.Destroy, Previous)
		end

		local self = setmetatable({}, Library)
		self.Connections = {} :: { RBXScriptConnection }
		self.Keybinds = {} :: { any }
		self.Flags = {} :: { [string]: { Save: () -> any, Load: (any) -> () } }
		self.Tabs = {} :: { Tab }
		self.ActiveTab = nil :: Tab?

		local Gui = Make("ScreenGui", {
			Name = "LibraryUI",
			ResetOnSpawn = false,
			ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
			IgnoreGuiInset = true,
		})

		-- holder moves window + shadow together
		local Holder: Frame = Make("Frame", {
			Name = "Holder",
			Size = UDim2.fromOffset(Layout.Size.X, Layout.Size.Y),
			-- anchored top-left (but centred on screen) so resizing only ever moves the bottom/right edges
			Position = UDim2.new(0.5, -Layout.Size.X / 2, 0.5, -Layout.Size.Y / 2),
			BackgroundTransparency = 1,
			Parent = Gui,
		})

		-- soft shadow: many thin layers with an eased falloff
		local ShadowLayers = 20
		local ShadowSize = 24
		for Index = 1, ShadowLayers do
			local Alpha = Index / ShadowLayers
			local Spread = math.floor(ShadowSize * Alpha + 0.5)
			local Layer = Make("Frame", {
				Name = "Shadow",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0.5, 0, 0.5, 6),
				Size = UDim2.new(1, Spread * 2, 1, Spread * 2),
				BackgroundColor3 = Color3.new(0, 0, 0),
				BackgroundTransparency = 1 - 0.035 * (1 - Alpha) ^ 1.5,
				BorderSizePixel = 0,
				ZIndex = 0,
				Parent = Holder,
			})
			Make("UICorner", { CornerRadius = UDim.new(0, Layout.Radius + Spread), Parent = Layer })
		end

		local Frame: Frame = Make("Frame", {
			Name = "Main",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Colors.Window,
			BorderSizePixel = 0,
			Active = true,
			ClipsDescendants = true,
			ZIndex = 1,
			Parent = Holder,
		})
		Make("UICorner", { CornerRadius = UDim.new(0, Layout.Radius), Parent = Frame })

		-- clean diagonal glare
		Make("UIGradient", {
			Rotation = 55,
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
				ColorSequenceKeypoint.new(0.5, Color3.fromRGB(215, 215, 220)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(190, 190, 196)),
			}),
			Parent = Frame,
		})

		-- containers
		local Gap = Layout.Gap
		local BodyY = Gap * 2 + Layout.TopBarHeight

		local Header = Panel("Header", Frame,
			UDim2.fromOffset(Gap, Gap),
			UDim2.fromOffset(Layout.SidebarWidth, Layout.TopBarHeight))

		local TopBar = Panel("TopBar", Frame,
			UDim2.fromOffset(Gap * 2 + Layout.SidebarWidth, Gap),
			UDim2.new(1, -(Gap * 3 + Layout.SidebarWidth), 0, Layout.TopBarHeight))

		-- body panels use fixed sizes so they never squash or re-layout while the
		-- window resizes; the window simply clips over them
		local BodyHeight = Layout.Size.Y - (BodyY + Gap)

		local Sidebar = Panel("Sidebar", Frame,
			UDim2.fromOffset(Gap, BodyY),
			UDim2.fromOffset(Layout.SidebarWidth, BodyHeight))

		local Content = Panel("Content", Frame,
			UDim2.fromOffset(Gap * 2 + Layout.SidebarWidth, BodyY),
			UDim2.fromOffset(Layout.Size.X - (Gap * 3 + Layout.SidebarWidth), BodyHeight))

		-- top bar: active page title on the left, minimize on the right
		local PageTitle: TextLabel = Make("TextLabel", {
			Name = "PageTitle",
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(12, 0),
			Size = UDim2.new(1, -56, 1, 0),
			FontFace = Fonts.Bold,
			Text = "",
			TextSize = 14,
			TextColor3 = Colors.Text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = TopBar,
		})

		local Minimize: TextButton = Make("TextButton", {
			Name = "Minimize",
			AutoButtonColor = false,
			Text = "",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -6, 0.5, 0),
			Size = UDim2.fromOffset(24, 24),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Parent = TopBar,
		})
		Make("UICorner", { CornerRadius = UDim.new(0, Layout.TabRadius), Parent = Minimize })

		local MinimizeIcon: Frame = Make("Frame", {
			Name = "Icon",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(10, 2),
			BackgroundColor3 = Colors.SubText,
			BorderSizePixel = 0,
			Parent = Minimize,
		})
		Make("UICorner", { CornerRadius = UDim.new(1, 0), Parent = MinimizeIcon })

		-- vertical bar grows in to turn the line into a "+" while minimized
		local MinimizeIconBar: Frame = Make("Frame", {
			Name = "IconBar",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(2, 0),
			BackgroundColor3 = Colors.SubText,
			BorderSizePixel = 0,
			Parent = Minimize,
		})
		Make("UICorner", { CornerRadius = UDim.new(1, 0), Parent = MinimizeIconBar })

		Minimize.MouseEnter:Connect(function()
			Tween(Minimize, FastTween, { BackgroundTransparency = 0.93 })
			Tween(MinimizeIcon, FastTween, { BackgroundColor3 = Colors.Text })
			Tween(MinimizeIconBar, FastTween, { BackgroundColor3 = Colors.Text })
		end)
		Minimize.MouseLeave:Connect(function()
			Tween(Minimize, FastTween, { BackgroundTransparency = 1 })
			Tween(MinimizeIcon, FastTween, { BackgroundColor3 = Colors.SubText })
			Tween(MinimizeIconBar, FastTween, { BackgroundColor3 = Colors.SubText })
		end)

		-- minimize collapses to the header + a short top bar holding only the button.
		-- the window's top-left corner stays put while it resizes.
		local Minimized = false
		local ButtonArea = 36
		local CollapsedSize = Vector2.new(
			Gap * 3 + Layout.SidebarWidth + ButtonArea,
			Gap * 2 + Layout.TopBarHeight
		)

		Minimize.Activated:Connect(function()
			Minimized = not Minimized

			-- body panels are hidden while minimized (shown again before expanding)
			if not Minimized then
				Sidebar.Visible = true
				Content.Visible = true
			end

			local To = if Minimized then CollapsedSize else Layout.Size
			Tween(Holder, ResizeTween, { Size = UDim2.fromOffset(To.X, To.Y) })
			Tween(PageTitle, FastTween, { TextTransparency = if Minimized then 1 else 0 })

			if Minimized then
				task.delay(ResizeTween.Time, function()
					if Minimized then
						Sidebar.Visible = false
						Content.Visible = false
					end
				end)
			end
			Tween(MinimizeIconBar, ResizeTween, { Size = UDim2.fromOffset(2, if Minimized then 10 else 0) })
		end)

		local HeaderInset = 4
		local TitleCard = ChromeCard("TitleCard", Header, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(1, -HeaderInset * 2, 1, -HeaderInset * 2),
		})

		Make("TextLabel", {
			Name = "Title",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(1, -16, 1, -6),
			FontFace = Fonts.Bold,
			Text = Title,
			TextScaled = true,
			TextColor3 = Colors.Text,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextYAlignment = Enum.TextYAlignment.Center,
			Parent = TitleCard,
		})

		-- sidebar: sliding selector sits behind the tab list
		local Pad = Layout.SidebarPadding
		local ProfileHeight = 44
		Make("UIPadding", {
			PaddingTop = UDim.new(0, Pad),
			PaddingBottom = UDim.new(0, Pad),
			PaddingLeft = UDim.new(0, Pad),
			PaddingRight = UDim.new(0, Pad),
			Parent = Sidebar,
		})

		local Selector: Frame = Make("Frame", {
			Name = "Selector",
			BackgroundColor3 = Colors.Selected,
			BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 0, Layout.TabHeight),
			Visible = false,
			ZIndex = 1,
			Parent = Sidebar,
		})
		PanelStyle(Selector, Layout.TabRadius)

		local TabList: Frame = Make("Frame", {
			Name = "TabList",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 1, -(ProfileHeight + Pad)),
			ZIndex = 2,
			Parent = Sidebar,
		})
		Make("UIListLayout", {
			Padding = UDim.new(0, Layout.TabSpacing),
			SortOrder = Enum.SortOrder.LayoutOrder,
			Parent = TabList,
		})

		-- profile card pinned to the bottom of the sidebar
		local LocalPlayer = Players.LocalPlayer

		local Profile = ChromeCard("Profile", Sidebar, {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, ProfileHeight),
		})

		local AvatarSize = ProfileHeight - 12
		local Avatar: ImageLabel = Make("ImageLabel", {
			Name = "Avatar",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 6, 0.5, 0),
			Size = UDim2.fromOffset(AvatarSize, AvatarSize),
			BackgroundColor3 = Colors.Window,
			BorderSizePixel = 0,
			Image = "",
			Parent = Profile,
		})
		Make("UICorner", { CornerRadius = UDim.new(1, 0), Parent = Avatar })

		-- chrome ring around the avatar
		local Ring = Make("UIStroke", {
			Color = Color3.new(1, 1, 1),
			Thickness = 1.5,
			Transparency = 0.15,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			Parent = Avatar,
		})
		Make("UIGradient", {
			Rotation = 45,
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(230, 230, 236)),
				ColorSequenceKeypoint.new(0.3, Color3.fromRGB(110, 110, 118)),
				ColorSequenceKeypoint.new(0.55, Color3.fromRGB(205, 205, 212)),
				ColorSequenceKeypoint.new(0.8, Color3.fromRGB(80, 80, 88)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(180, 180, 188)),
			}),
			Parent = Ring,
		})

		local TextX = AvatarSize + 14
		ScrollingText(Profile, {
			Name = "DisplayName",
			Position = UDim2.new(0, TextX, 0.5, -14),
			Size = UDim2.new(1, -(TextX + 6), 0, 15),
			FontFace = Fonts.Bold,
			Text = LocalPlayer.DisplayName,
			TextSize = 13,
			TextColor3 = Colors.Text,
		})
		ScrollingText(Profile, {
			Name = "Username",
			Position = UDim2.new(0, TextX, 0.5, 1),
			Size = UDim2.new(1, -(TextX + 6), 0, 13),
			FontFace = Fonts.Regular,
			Text = "@" .. LocalPlayer.Name,
			TextSize = 11,
			TextColor3 = Colors.SubText,
		})

		task.spawn(function()
			local Ok, Image = pcall(
				Players.GetUserThumbnailAsync, Players,
				LocalPlayer.UserId,
				Enum.ThumbnailType.HeadShot,
				Enum.ThumbnailSize.Size150x150
			)
			if Ok and Avatar.Parent then
				Avatar.Image = Image
			end
		end)

		-- dragging (anywhere on the window except buttons)
		-- smooth dragging: input sets a target, the window eases toward it each frame
		local RunService = game:GetService("RunService")
		local DragSmoothing = 22 -- higher = snappier
		local Dragging = false
		local DragStart = Vector2.zero
		local StartPosition = Holder.Position
		local DragTarget: UDim2? = nil

		table.insert(self.Connections, RunService.RenderStepped:Connect(function(DeltaTime: number)
			if not DragTarget then
				return
			end
			local Current = Holder.Position
			local Alpha = 1 - math.exp(-DragSmoothing * DeltaTime)
			local X = Current.X.Offset + (DragTarget.X.Offset - Current.X.Offset) * Alpha
			local Y = Current.Y.Offset + (DragTarget.Y.Offset - Current.Y.Offset) * Alpha
			if not Dragging and math.abs(DragTarget.X.Offset - X) < 0.25 and math.abs(DragTarget.Y.Offset - Y) < 0.25 then
				Holder.Position = DragTarget
				DragTarget = nil
				return
			end
			Holder.Position = UDim2.new(Current.X.Scale, X, Current.Y.Scale, Y)
		end))

		local function IsPointer(Input: InputObject): boolean
			return Input.UserInputType == Enum.UserInputType.MouseButton1
				or Input.UserInputType == Enum.UserInputType.Touch
		end

		table.insert(self.Connections, Frame.InputBegan:Connect(function(Input: InputObject)
			if IsPointer(Input) then
				Dragging = true
				DragStart = Vector2.new(Input.Position.X, Input.Position.Y)
				StartPosition = DragTarget or Holder.Position
			end
		end))

		table.insert(self.Connections, UserInputService.InputChanged:Connect(function(Input: InputObject)
			if not Dragging then
				return
			end
			local Type = Input.UserInputType
			if Type == Enum.UserInputType.MouseMovement or Type == Enum.UserInputType.Touch then
				local Delta = Vector2.new(Input.Position.X, Input.Position.Y) - DragStart
				DragTarget = UDim2.new(
					StartPosition.X.Scale, StartPosition.X.Offset + Delta.X,
					StartPosition.Y.Scale, StartPosition.Y.Offset + Delta.Y
				)
			end
		end))

		table.insert(self.Connections, UserInputService.InputEnded:Connect(function(Input: InputObject)
			if IsPointer(Input) then
				Dragging = false
			end
		end))

		-- show/hide animation: everything fades while sliding a few pixels (no scaling,
		-- so text never re-rounds its size mid-animation).
		-- children move into a temporary CanvasGroup (padded so the shadow isn't clipped)
		-- for the fade, then move back so the window renders crisply without a canvas.
		local IntroPadding = 40
		local HiddenOffset = 8
		local FadeInfo = TweenInfo.new(0.45, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

		local Visible = false
		local FadeToken = 0
		local ActiveFader: CanvasGroup? = nil
		local FadedChildren: { Instance } = {}

		local function Restore()
			for _, Child in FadedChildren do
				Child.Parent = Holder
			end
			table.clear(FadedChildren)
			if ActiveFader then
				ActiveFader:Destroy()
				ActiveFader = nil
			end
		end

		local function SetVisible(Show: boolean)
			if not Show and ActiveList.Close then
				ActiveList.Close()
			end
			if not Show and ActivePopup.Close then
				ActivePopup.Close()
			end
			if Show == Visible then
				return
			end
			Visible = Show
			FadeToken += 1
			local Token = FadeToken

			-- interrupting a running fade: start from its current transparency and offset
			local StartTransparency = if Show then 1 else 0
			local StartOffset = if Show then HiddenOffset else 0
			if ActiveFader then
				StartTransparency = ActiveFader.GroupTransparency
				local Inner = ActiveFader:FindFirstChild("Inner") :: Frame?
				if Inner then
					StartOffset = Inner.Position.Y.Offset - IntroPadding
				end
			end
			Restore()

			local Fader: CanvasGroup = Make("CanvasGroup", {
				Name = "Fader",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.new(1, IntroPadding * 2, 1, IntroPadding * 2),
				BackgroundTransparency = 1,
				GroupTransparency = StartTransparency,
				Parent = Holder,
			})
			local FaderInner: Frame = Make("Frame", {
				Name = "Inner",
				Position = UDim2.fromOffset(IntroPadding, IntroPadding + StartOffset),
				Size = UDim2.new(1, -IntroPadding * 2, 1, -IntroPadding * 2),
				BackgroundTransparency = 1,
				Parent = Fader,
			})
			for _, Child in Holder:GetChildren() do
				if Child ~= Fader then
					Child.Parent = FaderInner
					table.insert(FadedChildren, Child)
				end
			end
			ActiveFader = Fader

			Gui.Enabled = true
			Tween(FaderInner, FadeInfo, {
				Position = UDim2.fromOffset(IntroPadding, IntroPadding + (if Show then 0 else HiddenOffset)),
			})
			local Fade = TweenService:Create(Fader, FadeInfo, { GroupTransparency = if Show then 0 else 1 })
			Fade.Completed:Connect(function(State)
				if Token ~= FadeToken or State ~= Enum.PlaybackState.Completed then
					return
				end
				Restore()
				if not Show then
					Gui.Enabled = false
				end
			end)
			Fade:Play()
		end

		-- Right Control toggles the window
		table.insert(self.Connections, UserInputService.InputBegan:Connect(function(Input: InputObject, Processed: boolean)
			if Input.KeyCode == Enum.KeyCode.RightControl and not UserInputService:GetFocusedTextBox() then
				SetVisible(not Visible)
			end
		end))

		self.SetVisible = function(_, Show: boolean)
			SetVisible(Show)
		end

		Gui.Parent = GetGuiParent()
		SetVisible(true)

		self.Gui = Gui
		self.Holder = Holder
		self.Frame = Frame
		self.Header = Header
		self.TopBar = TopBar
		self.PageTitle = PageTitle
		self.Sidebar = Sidebar
		self.Content = Content
		self.Selector = Selector
		self.TabList = TabList

		Env[EnvKey] = self
		Current.Window = self
		return self
	end

	local function SelectorOffset(Index: number): UDim2
		return UDim2.fromOffset(0, (Index - 1) * (Layout.TabHeight + Layout.TabSpacing))
	end

	local TabIconSize = 18
	local GlowInfo = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

	-- Glow: 1 = hidden, lower = brighter halo behind the icon.
	-- Active: only the selected tab's text gets the (much subtler) sheen + glow.
	local function TintTab(Tab: Tab, Color: Color3, Glow: number?, Active: boolean?)
		Tween(Tab.Label, FastTween, { TextColor3 = Color })
		if Active ~= nil then
			Tab.TextSheen.Enabled = Active
			Tween(Tab.TextGlow, GlowInfo, { Transparency = if Active then 0.94 else 1 })
		end
		if Tab.Icon then
			Tween(Tab.Icon, FastTween, { ImageColor3 = Color })
		end
		if Tab.Glow and Glow then
			Tween(Tab.Glow, GlowInfo, { ImageTransparency = Glow })
		end
	end

	function Library.SelectTab(self, Tab: Tab)
		local Previous: Tab? = self.ActiveTab
		if Previous == Tab then
			return
		end
		self.ActiveTab = Tab

		-- slide the selector (snap on first selection)
		if Previous then
			Tween(self.Selector, SlideTween, { Position = SelectorOffset(Tab.Index) })
		else
			self.Selector.Position = SelectorOffset(Tab.Index)
			self.Selector.Visible = true
		end

		-- top bar title: quick fade + slide to the new name
		local PageTitle: TextLabel = self.PageTitle
		if Previous then
			local FadeOut = TweenService:Create(PageTitle, FastTween, { TextTransparency = 1 })
			FadeOut:Play()
			task.delay(FastTween.Time, function()
				if self.ActiveTab ~= Tab then
					return
				end
				PageTitle.Text = Tab.Name
				PageTitle.Position = UDim2.fromOffset(18, 0)
				Tween(PageTitle, SlideTween, { TextTransparency = 0, Position = UDim2.fromOffset(12, 0) })
			end)
		else
			PageTitle.Text = Tab.Name
		end

		-- labels
		if Previous then
			TintTab(Previous, Colors.SubText, 1, false)
		end
		TintTab(Tab, Colors.Text, 0.72, true)

		-- pages: old fades out, new slides up and fades in from the direction of travel
		if Previous then
			local OldPage = Previous.Page
			Tween(OldPage, FastTween, { GroupTransparency = 1 })
			task.delay(FastTween.Time, function()
				if self.ActiveTab ~= Previous then
					OldPage.Visible = false
				end
			end)
		end

		local Direction = if Previous and Previous.Index > Tab.Index then -1 else 1
		local Page = Tab.Page
		Page.Visible = true
		Page.GroupTransparency = 1
		Page.Position = UDim2.fromOffset(0, 12 * Direction)
		Tween(Page, SlideTween, { GroupTransparency = 0, Position = UDim2.fromOffset(0, 0) })
	end

	local ColumnGap = 8
	local GroupboxHeaderHeight = 28

	local RunService = game:GetService("RunService")
	local CreatePopup: (Title: string, Anchor: GuiObject) -> any
	local MakeSwatch: (Parent: Instance) -> (ImageButton, Frame)
	local AttachColorPicker: (ImageButton, Frame, string, Color3?, ((Color3, number) -> ())?, number?) -> any
	local MaxRowPickers = 3

	local function RegisterPicker(Owner: any, Name: string, Picker: any): any
		Register(Owner, Name, function()
			return { Color = Picker.Value:ToHex(), Alpha = Picker.Alpha }
		end, function(Value)
			if type(Value) == "table" and type(Value.Color) == "string" then
				local Ok, Color = pcall(Color3.fromHex, Value.Color)
				if Ok then
					Picker:Set(Color, tonumber(Value.Alpha))
				end
			end
		end)
		return Picker
	end
	type KeybindOptions = {
		Default: EnumItem?,
		Mode: string?,
	}
	local KeybindIcon: (Parent: Instance) -> ImageButton
	local AttachKeybind: (Icon: ImageButton, Name: string, Config: KeybindOptions?, Callback: ((boolean) -> ())?) -> any
	local AccessoryGap = 6
	local ElementTween = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local ClickFlashTween = TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local ClickSettleTween = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local GearSize = 14
	local PopupWidth = 190
	local PopupTween = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

	local GroupboxMethods = {}
	GroupboxMethods.__index = GroupboxMethods

	local SwitchSize = Vector2.new(28, 14)
	local KnobSize = 10
	local KnobInset = (SwitchSize.Y - KnobSize) / 2

	-- simple, even easing for elements
	local ToggleTween = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local ToggleColorTween = ToggleTween
	local SliderHeight = 6
	local SliderTween = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

	-- Groupbox:Toggle("Name", Default?, Callback?) -> toggle with :Set(Value)
	function GroupboxMethods.Toggle(self: Groupbox, Name: string, Default: boolean?, Callback: ((boolean) -> ())?): Toggle
		self.Elements += 1

		local Row: TextButton = Make("TextButton", {
			Name = Name,
			AutoButtonColor = false,
			Text = "",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 20),
			LayoutOrder = self.Elements,
			Parent = self.Body,
		})

		local Label: TextLabel = Make("TextLabel", {
			Name = "Label",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, -(SwitchSize.X + 8), 1, 0),
			FontFace = Fonts.Medium,
			Text = Name,
			TextSize = 12,
			TextColor3 = Colors.SubText,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = Row,
		})

		-- switch track: dark when off, chrome-white when on
		local Track: Frame = Make("Frame", {
			Name = "Switch",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(1, 0.5),
			Size = UDim2.fromOffset(SwitchSize.X, SwitchSize.Y),
			BackgroundColor3 = Colors.Window,
			BorderSizePixel = 0,
			Parent = Row,
		})
		Make("UICorner", { CornerRadius = UDim.new(1, 0), Parent = Track })
		Make("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(200, 200, 208)),
			Parent = Track,
		})
		local TrackStroke = EdgeHighlight(Track, 0.88)
		Glare(Track)

		local Knob: Frame = Make("Frame", {
			Name = "Knob",
			AnchorPoint = Vector2.new(0.5, 0.5),
			ZIndex = 3, -- above the track glare
			Position = UDim2.new(0, KnobInset + KnobSize / 2, 0.5, 0),
			Size = UDim2.fromOffset(KnobSize, KnobSize),
			BackgroundColor3 = Colors.SubText,
			BorderSizePixel = 0,
			Parent = Track,
		})
		Make("UICorner", { CornerRadius = UDim.new(1, 0), Parent = Knob })

		local Toggle = {
			Value = false,
			Callback = Callback,
		} :: Toggle

		local function Render(Instant: boolean)
			local On = Toggle.Value
			local Info = if Instant then TweenInfo.new(0) else ToggleTween
			local ColorInfo = if Instant then TweenInfo.new(0) else ToggleColorTween

			Tween(Track, ColorInfo, { BackgroundColor3 = if On then Colors.Text else Colors.Window })
			Tween(TrackStroke, ColorInfo, { Transparency = if On then 0.6 else 0.88 })
			Tween(Label, ColorInfo, { TextColor3 = if On then Colors.Text else Colors.SubText })
			Tween(Knob, ColorInfo, { BackgroundColor3 = if On then Colors.Window else Colors.SubText })
			Tween(Knob, Info, {
				Position = if On
					then UDim2.new(1, -(KnobInset + KnobSize / 2), 0.5, 0)
					else UDim2.new(0, KnobInset + KnobSize / 2, 0.5, 0),
			})
		end

		function Toggle.Set(this: Toggle, Value: boolean)
			if this.Value == Value then
				return
			end
			this.Value = Value
			Render(false)
			if this.Callback then
				task.spawn(this.Callback, Value)
			end
		end

		Row.Activated:Connect(function()
			Toggle:Set(not Toggle.Value)
		end)
		Row.MouseEnter:Connect(function()
			if not Toggle.Value then
				Tween(Label, FastTween, { TextColor3 = Colors.Text })
			end
		end)
		Row.MouseLeave:Connect(function()
			if not Toggle.Value then
				Tween(Label, FastTween, { TextColor3 = Colors.SubText })
			end
		end)

		-- Toggle:Settings() -> adds a gear left of the switch and returns a popup panel
		-- that holds its own elements (:Toggle, :Slider, ...)
		-- extras that sit left of the switch, laid out right-to-left:
		-- settings gear (closest), then keybind, then colour swatches
		local Accessories: { { Object: GuiObject, Priority: number, Order: number } } = {}
		local PickerCount = 0

		local function AddAccessory(Object: GuiObject, Priority: number)
			table.insert(Accessories, { Object = Object, Priority = Priority, Order = #Accessories })
			table.sort(Accessories, function(A, B)
				if A.Priority ~= B.Priority then
					return A.Priority < B.Priority
				end
				return A.Order < B.Order
			end)

			local X = SwitchSize.X + AccessoryGap
			for _, Accessory in Accessories do
				Accessory.Object.AnchorPoint = Vector2.new(1, 0.5)
				Accessory.Object.Position = UDim2.new(1, -X, 0.5, 0)
				X += Accessory.Object.Size.X.Offset + AccessoryGap
			end
			Label.Size = UDim2.new(1, -(X + 2), 1, 0)
		end

		-- Toggle:Keybind({ Default, Mode }?, Callback?) -> keyboard icon left of the gear;
		-- the keybind drives this toggle (hold / toggle / always)
		local RowKeybind = nil
		function Toggle.Keybind(this: Toggle, Config: KeybindOptions?, KeybindCallback: ((boolean) -> ())?)
			if RowKeybind then
				return RowKeybind
			end
			local Icon = KeybindIcon(Row)
			AddAccessory(Icon, 2)
			RowKeybind = AttachKeybind(Icon, Name, Config, function(Active: boolean)
				this:Set(Active)
				if KeybindCallback then
					KeybindCallback(Active)
				end
			end)
			return RowKeybind
		end

		-- Toggle:ColorPicker(Default?, Callback?, DefaultAlpha?) -> picker; up to 3 per toggle
		function Toggle.ColorPicker(
			this: Toggle,
			Default: Color3?,
			PickerCallback: ((Color3, number) -> ())?,
			DefaultAlpha: number?
		)
			assert(PickerCount < MaxRowPickers, "a toggle can hold at most " .. MaxRowPickers .. " colour pickers")
			PickerCount += 1

			local Swatch, SwatchFill = MakeSwatch(Row)
			Swatch.Name = "Swatch" .. PickerCount
			AddAccessory(Swatch, 3)

			local Title = if PickerCount == 1 then Name else Name .. " " .. PickerCount
			return RegisterPicker(self, Name .. ".Color" .. PickerCount, AttachColorPicker(Swatch, SwatchFill, Title, Default, PickerCallback, DefaultAlpha))
		end

		local SettingsPanel = nil
		function Toggle.Settings(this: Toggle)
			if SettingsPanel then
				return SettingsPanel
			end
			local GearImage = GetAsset("Gear")

			local Gear: ImageButton = Make("ImageButton", {
				Name = "Settings",
				AutoButtonColor = false,
				BackgroundTransparency = 1,
				Size = UDim2.fromOffset(GearSize, GearSize),
				Image = GearImage or "",
				ImageColor3 = Colors.SubText,
				Parent = Row,
			})
			AddAccessory(Gear, 1)
			local GearRotation = 0

			SettingsPanel = CreatePopup(Name, Gear)

			Gear.MouseEnter:Connect(function()
				Tween(Gear, FastTween, { ImageColor3 = Colors.Text })
			end)
			Gear.MouseLeave:Connect(function()
				if not SettingsPanel.IsOpen then
					Tween(Gear, FastTween, { ImageColor3 = Colors.SubText })
				end
			end)
			Gear.Activated:Connect(function()
				GearRotation += 90
				Tween(Gear, PopupTween, { Rotation = GearRotation })
				SettingsPanel:SetOpen(not SettingsPanel.IsOpen)
			end)
			SettingsPanel.OnClosed = function()
				Tween(Gear, FastTween, { ImageColor3 = Colors.SubText })
			end

			return SettingsPanel
		end

		Toggle.Value = Default == true
		Render(true)
		Register(self, Name, function()
			return Toggle.Value
		end, function(Value)
			Toggle:Set(Value == true)
		end)
		return Toggle
	end


	-- settings popup: a small panel anchored under its gear button. it reveals by
	-- growing its clip height (no scaling, so text stays crisp), follows the window
	-- while open, and closes on an outside click or when another popup opens.
	CreatePopup = function(Title: string, Anchor: GuiObject)
		local ScreenGui = Anchor:FindFirstAncestorOfClass("ScreenGui") :: ScreenGui

		local Clip: Frame = Make("Frame", {
			Name = Title .. "Settings",
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(PopupWidth, 0),
			ClipsDescendants = true,
			Visible = false,
			ZIndex = 50,
			Parent = ScreenGui,
		})

		local Panel: Frame = Make("Frame", {
			Name = "Panel",
			BackgroundColor3 = Colors.Groupbox,
			BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			ZIndex = 50,
			Parent = Clip,
		})
		PanelStyle(Panel, Layout.TabRadius)

		Make("TextLabel", {
			Name = "Title",
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(10, 0),
			Size = UDim2.new(1, -20, 0, 26),
			FontFace = Fonts.Bold,
			Text = Title,
			TextSize = 12,
			TextColor3 = Colors.Text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 50,
			Parent = Panel,
		})
		Make("Frame", {
			Name = "Divider",
			Position = UDim2.fromOffset(0, 26),
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 0.94,
			BorderSizePixel = 0,
			ZIndex = 50,
			Parent = Panel,
		})

		local Body: Frame = Make("Frame", {
			Name = "Body",
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(0, 27),
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			ZIndex = 50,
			Parent = Panel,
		})
		Make("UIPadding", {
			PaddingTop = UDim.new(0, 8),
			PaddingBottom = UDim.new(0, 8),
			PaddingLeft = UDim.new(0, 10),
			PaddingRight = UDim.new(0, 10),
			Parent = Body,
		})
		Make("UIListLayout", {
			Padding = UDim.new(0, 6),
			SortOrder = Enum.SortOrder.LayoutOrder,
			Parent = Body,
		})

		local Popup = setmetatable({
			Name = Title,
			Frame = Clip,
			Body = Body,
			Elements = 0,
			IsOpen = false,
			OnClosed = nil :: (() -> ())?,
		}, GroupboxMethods) :: any

		local Follow: RBXScriptConnection? = nil
		local Outside: RBXScriptConnection? = nil

		-- keep the popup under its gear, right edges aligned
		local function Place()
			-- convert to this ScreenGui's space (it ignores the top-bar inset)
			local Position = Anchor.AbsolutePosition - ScreenGui.AbsolutePosition
			local Size = Anchor.AbsoluteSize
			Clip.Position = UDim2.fromOffset(
				math.round(Position.X + Size.X - PopupWidth + 4),
				math.round(Position.Y + Size.Y + 6)
			)
		end

		local function IsInside(Object: GuiObject, Point: Vector2): boolean
			local Position = Object.AbsolutePosition
			local Size = Object.AbsoluteSize
			return Point.X >= Position.X and Point.X <= Position.X + Size.X
				and Point.Y >= Position.Y and Point.Y <= Position.Y + Size.Y
		end

		function Popup.SetOpen(this, Open: boolean)
			if this.IsOpen == Open then
				return
			end
			this.IsOpen = Open

			if Open then
				if ActivePopup.Close then
					ActivePopup.Close()
				end
				ActivePopup.Close = function()
					this:SetOpen(false)
				end

				Place()
				Clip.Visible = true
				Follow = RunService.RenderStepped:Connect(Place)
				Outside = UserInputService.InputBegan:Connect(function(Input: InputObject)
					local Type = Input.UserInputType
					if Type ~= Enum.UserInputType.MouseButton1 and Type ~= Enum.UserInputType.Touch then
						return
					end
					local Point = Vector2.new(Input.Position.X, Input.Position.Y)
					local InList = ActiveList.Frame ~= nil and IsInside(ActiveList.Frame, Point)
					if not InList and not IsInside(Clip, Point) and not IsInside(Anchor, Point) then
						this:SetOpen(false)
					end
				end)
				Tween(Clip, PopupTween, { Size = UDim2.fromOffset(PopupWidth, Panel.AbsoluteSize.Y) })
			else
				if ActivePopup.Close then
					ActivePopup.Close = nil
				end
				if Outside then
					Outside:Disconnect()
					Outside = nil
				end
				local Collapse = TweenService:Create(Clip, PopupTween, { Size = UDim2.fromOffset(PopupWidth, 0) })
				Collapse.Completed:Once(function()
					if not this.IsOpen then
						Clip.Visible = false
						if Follow then
							Follow:Disconnect()
							Follow = nil
						end
					end
				end)
				Collapse:Play()
				if this.OnClosed then
					this.OnClosed()
				end
			end
		end

		-- grow/shrink with its contents while open
		Panel:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			if Popup.IsOpen then
				Clip.Size = UDim2.fromOffset(PopupWidth, Panel.AbsoluteSize.Y)
			end
		end)

		return Popup
	end

	-- chrome surface used by buttons, dropdown fields and dropdown lists (no outline)
	local function ChromeSurface(Object: GuiObject)
		Make("UICorner", { CornerRadius = UDim.new(0, Layout.TabRadius), Parent = Object })
		Make("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(205, 205, 212)),
			Parent = Object,
		})
	end

	-- flat rounded surface (no gradient), used by dropdowns and overlays
	local function FlatSurface(Object: GuiObject)
		Make("UICorner", { CornerRadius = UDim.new(0, Layout.TabRadius), Parent = Object })
	end

	-- chrome sheen on text/icons
	local function ChromeText(Object: GuiObject)
		Make("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(200, 200, 210)),
			Parent = Object,
		})
	end

	local DropdownItemHeight = 24
	local DropdownMaxItems = 6

	-- dropdown list overlay: opens under Anchor at its width, unrolls like popups,
	-- follows the window, closes on pick / outside click / when another list opens
	-- IsSelected(Option) decides the bold/white state; Multi keeps the list open on pick
	local function OpenList(Anchor: GuiObject, Options: { string }, IsSelected: (string) -> boolean, OnPick: (string) -> (), Multi: boolean?)
		if ActiveList.Close then
			ActiveList.Close()
		end
		local ScreenGui = Anchor:FindFirstAncestorOfClass("ScreenGui") :: ScreenGui
		local Visible = math.min(#Options, DropdownMaxItems)
		local Height = Visible * DropdownItemHeight + 8

		local Clip: Frame = Make("Frame", {
			Name = "DropdownList",
			BackgroundTransparency = 1,
			ClipsDescendants = true,
			ZIndex = 80,
			Parent = ScreenGui,
		})
		local Panel: Frame = Make("Frame", {
			Name = "Panel",
			BackgroundColor3 = Colors.Selected,
			BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 0, Height),
			ZIndex = 80,
			Parent = Clip,
		})
		ChromeSurface(Panel)

		local List: ScrollingFrame = Make("ScrollingFrame", {
			Name = "Items",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(4, 4),
			Size = UDim2.new(1, -8, 1, -8),
			CanvasSize = UDim2.fromOffset(0, #Options * DropdownItemHeight),
			ScrollBarThickness = if #Options > DropdownMaxItems then 2 else 0,
			ScrollBarImageColor3 = Colors.SubText,
			ZIndex = 81,
			Parent = Panel,
		})
		Make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Parent = List })

		local Closed = false
		local Follow: RBXScriptConnection
		local Outside: RBXScriptConnection

		local function Place()
			local Position = Anchor.AbsolutePosition - ScreenGui.AbsolutePosition
			Clip.Position = UDim2.fromOffset(math.round(Position.X), math.round(Position.Y + Anchor.AbsoluteSize.Y + 4))
			Clip.Size = UDim2.fromOffset(Anchor.AbsoluteSize.X, Clip.Size.Y.Offset)
		end

		local function Close()
			if Closed then
				return
			end
			Closed = true
			if ActiveList.Close == Close then
				ActiveList.Close = nil
				ActiveList.Frame = nil
			end
			Outside:Disconnect()
			local Collapse = TweenService:Create(Clip, PopupTween, { Size = UDim2.fromOffset(Clip.Size.X.Offset, 0) })
			Collapse.Completed:Once(function()
				Follow:Disconnect()
				Clip:Destroy()
			end)
			Collapse:Play()
		end

		for Index, Option in Options do
			local Item: TextButton = Make("TextButton", {
				Name = Option,
				AutoButtonColor = false,
				Text = "",
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, DropdownItemHeight),
				LayoutOrder = Index,
				ZIndex = 82,
				Parent = List,
			})
			local ItemLabel: TextLabel = Make("TextLabel", {
				BackgroundTransparency = 1,
				Position = UDim2.fromOffset(8, 0),
				Size = UDim2.new(1, -16, 1, 0),
				FontFace = if IsSelected(Option) then Fonts.Bold else Fonts.Medium,
				Text = Option,
				TextSize = 12,
				TextColor3 = if IsSelected(Option) then Colors.Text else Colors.SubText,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				ZIndex = 83,
				Parent = Item,
			})
			-- selection is shown by bold white text only; hover just brightens the text
			Item.MouseEnter:Connect(function()
				Tween(ItemLabel, ElementTween, { TextColor3 = Colors.Text })
			end)
			Item.MouseLeave:Connect(function()
				Tween(ItemLabel, ElementTween, { TextColor3 = if IsSelected(Option) then Colors.Text else Colors.SubText })
			end)
			Item.Activated:Connect(function()
				if not Multi then
					Close()
				end
				OnPick(Option)
				ItemLabel.FontFace = if IsSelected(Option) then Fonts.Bold else Fonts.Medium
			end)
		end

		Clip.Size = UDim2.fromOffset(Anchor.AbsoluteSize.X, 0)
		Place()
		Follow = RunService.RenderStepped:Connect(Place)
		Outside = UserInputService.InputBegan:Connect(function(Input: InputObject)
			local Type = Input.UserInputType
			if Type ~= Enum.UserInputType.MouseButton1 and Type ~= Enum.UserInputType.Touch then
				return
			end
			local Point = Vector2.new(Input.Position.X, Input.Position.Y)
			local function Inside(Object: GuiObject): boolean
				local P, S = Object.AbsolutePosition, Object.AbsoluteSize
				return Point.X >= P.X and Point.X <= P.X + S.X and Point.Y >= P.Y and Point.Y <= P.Y + S.Y
			end
			if not Inside(Clip) and not Inside(Anchor) then
				Close()
			end
		end)

		ActiveList.Close = Close
		ActiveList.Frame = Clip
		Tween(Clip, PopupTween, { Size = UDim2.fromOffset(Anchor.AbsoluteSize.X, Height) })
		return Close
	end

	type DropdownOptions = {
		Options: { string },
		Default: any?, -- string, or { string } when Multi
		Multi: boolean?,
		NoSave: boolean?,
	}

	-- Groupbox:Dropdown("Name", { Options = {...}, Default? }, Callback?) -> dropdown with :Set(Value)
	function GroupboxMethods.Dropdown(self: Groupbox, Name: string, Config: DropdownOptions, Callback: ((string) -> ())?)
		self.Elements += 1
		local Options = Config.Options

		local Row: Frame = Make("Frame", {
			Name = Name,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 44),
			LayoutOrder = self.Elements,
			Parent = self.Body,
		})
		Make("TextLabel", {
			Name = "Label",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 16),
			FontFace = Fonts.Medium,
			Text = Name,
			TextSize = 12,
			TextColor3 = Colors.Text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = Row,
		})

		local Field: TextButton = Make("TextButton", {
			Name = "Field",
			AutoButtonColor = false,
			Text = "",
			BackgroundColor3 = Colors.Selected,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(0, 18),
			Size = UDim2.new(1, 0, 0, 26),
			Parent = Row,
		})
		ChromeSurface(Field)

		local ValueLabel: TextLabel = Make("TextLabel", {
			Name = "Value",
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(10, 0),
			Size = UDim2.new(1, -34, 1, 0),
			FontFace = Fonts.Medium,
			Text = "",
			TextSize = 12,
			TextColor3 = Colors.Text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 3,
			Parent = Field,
		})

		local Chevron: ImageLabel = Make("ImageLabel", {
			Name = "Chevron",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -8, 0.5, 0),
			Size = UDim2.fromOffset(12, 12),
			Image = GetAsset("Chevron") or "",
			ImageColor3 = Colors.SubText,
			ZIndex = 3,
			Parent = Field,
		})


		local Multi = Config.Multi == true
		local Dropdown = {
			Value = if Multi then table.clone(Config.Default or {}) else Config.Default or Options[1] or "",
			Multi = Multi,
			Callback = Callback,
		}
		local CloseList: (() -> ())? = nil

		local function Render()
			if Multi then
				-- keep the option order, not the pick order
				local Picked = {}
				for _, Option in Options do
					if table.find(Dropdown.Value, Option) then
						table.insert(Picked, Option)
					end
				end
				ValueLabel.Text = if #Picked == 0 then "None" else table.concat(Picked, ", ")
				ValueLabel.TextColor3 = if #Picked == 0 then Colors.SubText else Colors.Text
			else
				ValueLabel.Text = Dropdown.Value
			end
		end

		-- single: Set("Head"); multi: Set({ "Head", "Torso" })
		function Dropdown.Set(this, Value: any)
			if Multi then
				local Clean = {}
				for _, Option in (if type(Value) == "table" then Value else {}) do
					if table.find(Options, Option) and not table.find(Clean, Option) then
						table.insert(Clean, Option)
					end
				end
				this.Value = Clean
			else
				if this.Value == Value then
					return
				end
				this.Value = Value
			end
			Render()
			if this.Callback then
				task.spawn(this.Callback, if Multi then table.clone(this.Value) else this.Value)
			end
		end

		-- replace the option list (keeps whatever is still valid)
		function Dropdown.SetOptions(this, NewOptions: { string })
			Options = NewOptions
			if Multi then
				this:Set(this.Value)
			elseif not table.find(Options, this.Value) then
				this:Set(Options[1] or "")
			else
				Render()
			end
		end

		local function IsSelected(Option: string): boolean
			return if Multi then table.find(Dropdown.Value, Option) ~= nil else Dropdown.Value == Option
		end

		local function Pick(Option: string)
			if Multi then
				local Next = table.clone(Dropdown.Value)
				local At = table.find(Next, Option)
				if At then
					table.remove(Next, At)
				else
					table.insert(Next, Option)
				end
				Dropdown:Set(Next)
			else
				Dropdown:Set(Option)
			end
		end

		if not Config.NoSave then
			Register(self, Name, function()
				return Dropdown.Value
			end, function(Value)
				Dropdown:Set(Value)
			end)
		end

		local Idle = Colors.Selected
		local Hovered = Color3.fromRGB(60, 60, 66)
		Field.MouseEnter:Connect(function()
			Tween(Field, ElementTween, { BackgroundColor3 = Hovered })
			Tween(Chevron, ElementTween, { ImageColor3 = Colors.Text })
		end)
		Field.MouseLeave:Connect(function()
			Tween(Field, ElementTween, { BackgroundColor3 = Idle })
			Tween(Chevron, ElementTween, { ImageColor3 = Colors.SubText })
		end)

		Field.Activated:Connect(function()
			if ActiveList.Frame and CloseList and ActiveList.Close == CloseList then
				CloseList()
				Tween(Chevron, PopupTween, { Rotation = 0 })
				return
			end
			Tween(Chevron, PopupTween, { Rotation = 180 })
			local ThisClose
			ThisClose = OpenList(Field, Options, IsSelected, Pick, Multi)
			CloseList = ThisClose
			-- reset the chevron whenever this list closes (pick, outside click, another list)
			task.spawn(function()
				while ActiveList.Close == ThisClose do
					task.wait()
				end
				Tween(Chevron, PopupTween, { Rotation = 0 })
			end)
		end)

		Render()
		return Dropdown
	end

	type TextboxOptions = {
		Default: string?,
		Placeholder: string?,
		ClearOnFocus: boolean?,
		NoSave: boolean?,
	}

	-- Groupbox:Textbox("Name", { Default?, Placeholder? }, Callback?) -> text field with :Set(Text)
	-- the callback fires when focus is lost (Enter or click away)
	function GroupboxMethods.Textbox(self: Groupbox, Name: string, Config: TextboxOptions?, Callback: ((string) -> ())?)
		local Options = Config or {}
		self.Elements += 1

		local Row: Frame = Make("Frame", {
			Name = Name,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 44),
			LayoutOrder = self.Elements,
			Parent = self.Body,
		})
		Make("TextLabel", {
			Name = "Label",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 16),
			FontFace = Fonts.Medium,
			Text = Name,
			TextSize = 12,
			TextColor3 = Colors.Text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = Row,
		})
		local Field: Frame = Make("Frame", {
			Name = "Field",
			BackgroundColor3 = Colors.Selected,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(0, 18),
			Size = UDim2.new(1, 0, 0, 26),
			Parent = Row,
		})
		ChromeSurface(Field)
		local Input: TextBox = Make("TextBox", {
			Name = "Input",
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(10, 0),
			Size = UDim2.new(1, -20, 1, 0),
			ClearTextOnFocus = Options.ClearOnFocus == true,
			FontFace = Fonts.Medium,
			Text = Options.Default or "",
			PlaceholderText = Options.Placeholder or "",
			PlaceholderColor3 = Colors.SubText,
			TextSize = 12,
			TextColor3 = Colors.Text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 3,
			Parent = Field,
		})

		local Textbox = { Value = Input.Text, Callback = Callback, Instance = Input }

		function Textbox.Set(this, Text: string)
			Input.Text = Text
			this.Value = Text
			if this.Callback then
				task.spawn(this.Callback, Text)
			end
		end

		local Idle = Colors.Selected
		local Hovered = Color3.fromRGB(60, 60, 66)
		Field.MouseEnter:Connect(function()
			Tween(Field, ElementTween, { BackgroundColor3 = Hovered })
		end)
		Field.MouseLeave:Connect(function()
			if not Input:IsFocused() then
				Tween(Field, ElementTween, { BackgroundColor3 = Idle })
			end
		end)
		Input.Focused:Connect(function()
			Tween(Field, ElementTween, { BackgroundColor3 = Hovered })
		end)
		Input.FocusLost:Connect(function()
			Tween(Field, ElementTween, { BackgroundColor3 = Idle })
			Textbox:Set(Input.Text)
		end)

		if not Options.NoSave then
			Register(self, Name, function()
				return Textbox.Value
			end, function(Value)
				if type(Value) == "string" then
					Textbox:Set(Value)
				end
			end)
		end
		return Textbox
	end

	type ListOptions = {
		Options: { string }?,
		Height: number?,
		Empty: string?,
	}

	-- Groupbox:List({ Options?, Height?, Empty? }, Callback?) -> selectable list with
	-- :SetOptions(Options) and :Set(Option?); never saved to configs
	function GroupboxMethods.List(self: Groupbox, Config: ListOptions?, Callback: ((string?) -> ())?)
		local Options = Config or {}
		self.Elements += 1

		local Holder: Frame = Make("Frame", {
			Name = "List",
			BackgroundColor3 = Colors.Selected,
			BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 0, Options.Height or 200),
			LayoutOrder = self.Elements,
			Parent = self.Body,
		})
		ChromeSurface(Holder)
		local Scroll: ScrollingFrame = Make("ScrollingFrame", {
			Name = "Items",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(4, 4),
			Size = UDim2.new(1, -8, 1, -8),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			CanvasSize = UDim2.new(),
			ScrollBarThickness = 2,
			ScrollBarImageColor3 = Colors.SubText,
			ZIndex = 3,
			Parent = Holder,
		})
		Make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Parent = Scroll })
		local EmptyLabel: TextLabel = Make("TextLabel", {
			Name = "Empty",
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			FontFace = Fonts.Medium,
			Text = Options.Empty or "Nothing here",
			TextSize = 12,
			TextColor3 = Colors.SubText,
			ZIndex = 3,
			Parent = Holder,
		})

		local List = { Value = nil :: string?, Options = {} :: { string }, Callback = Callback }
		local Labels: { [string]: TextLabel } = {}

		local function Paint(Instant: boolean?)
			for Option, Label in Labels do
				local On = Option == List.Value
				Label.FontFace = if On then Fonts.Bold else Fonts.Medium
				Tween(Label, if Instant then TweenInfo.new(0) else ElementTween, {
					TextColor3 = if On then Colors.Text else Colors.SubText,
				})
			end
		end

		function List.Set(this, Option: string?)
			if Option and not table.find(this.Options, Option) then
				Option = nil
			end
			this.Value = Option
			Paint()
			if this.Callback then
				task.spawn(this.Callback, Option)
			end
		end

		function List.SetOptions(this, NewOptions: { string })
			for _, Child in Scroll:GetChildren() do
				if Child:IsA("GuiObject") then
					Child:Destroy()
				end
			end
			table.clear(Labels)
			this.Options = table.clone(NewOptions)
			EmptyLabel.Visible = #NewOptions == 0

			for Index, Option in NewOptions do
				local Item: TextButton = Make("TextButton", {
					Name = Option,
					AutoButtonColor = false,
					Text = "",
					BackgroundTransparency = 1,
					Size = UDim2.new(1, 0, 0, DropdownItemHeight),
					LayoutOrder = Index,
					ZIndex = 3,
					Parent = Scroll,
				})
				local Label: TextLabel = Make("TextLabel", {
					BackgroundTransparency = 1,
					Position = UDim2.fromOffset(8, 0),
					Size = UDim2.new(1, -16, 1, 0),
					FontFace = Fonts.Medium,
					Text = Option,
					TextSize = 12,
					TextColor3 = Colors.SubText,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTruncate = Enum.TextTruncate.AtEnd,
					ZIndex = 4,
					Parent = Item,
				})
				Labels[Option] = Label
				Item.MouseEnter:Connect(function()
					Tween(Label, ElementTween, { TextColor3 = Colors.Text })
				end)
				Item.MouseLeave:Connect(function()
					Tween(Label, ElementTween, { TextColor3 = if List.Value == Option then Colors.Text else Colors.SubText })
				end)
				Item.Activated:Connect(function()
					List:Set(Option)
				end)
			end

			-- keep the selection if it still exists
			if List.Value and not table.find(NewOptions, List.Value) then
				List.Value = nil
			end
			Paint(true)
		end

		List:SetOptions(Options.Options or {})
		return List
	end

	local KeybindModes = { "Hold", "Toggle", "Always" }

	local function KeyName(Key: EnumItem?): string
		if not Key then
			return "None"
		end
		local Short = {
			MouseButton1 = "M1",
			MouseButton2 = "M2",
			MouseButton3 = "M3",
			LeftShift = "LShift",
			RightShift = "RShift",
			LeftControl = "LCtrl",
			RightControl = "RCtrl",
			LeftAlt = "LAlt",
			RightAlt = "RAlt",
		}
		return Short[Key.Name] or Key.Name
	end

	-- plain keyboard icon button (same treatment as the settings gear)
	KeybindIcon = function(Parent: Instance): ImageButton
		local Icon: ImageButton = Make("ImageButton", {
			Name = "Keybind",
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(16, 16),
			Image = GetAsset("Keyboard") or "",
			ImageColor3 = Colors.SubText,
			Parent = Parent,
		})
		ChromeText(Icon)
		return Icon
	end

	-- wires a keybind to an icon: popup with a key field + mode dropdown, input handling,
	-- and registration in the window's keybind list
	AttachKeybind = function(Icon: ImageButton, Name: string, Config: KeybindOptions?, Callback: ((boolean) -> ())?)
		local Options = Config or {}
		local Window = Current.Window

		local Keybind = {
			Name = Name,
			Key = Options.Default,
			Mode = Options.Mode or "Toggle",
			Active = false,
			Callback = Callback,
			Changed = nil :: (() -> ())?,
		}

		local function Notify()
			if Window and Window.RefreshKeybinds then
				Window:RefreshKeybinds()
			end
			if Keybind.Changed then
				Keybind.Changed()
			end
		end

		local function SetActive(Active: boolean)
			if Keybind.Active == Active then
				return
			end
			Keybind.Active = Active
			Notify()
			if Keybind.Callback then
				task.spawn(Keybind.Callback, Active)
			end
		end

		-- popup: key field + mode dropdown
		local Popup = CreatePopup(Name, Icon)

		local KeyRow: Frame = Make("Frame", {
			Name = "KeyRow",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 44),
			LayoutOrder = 1,
			Parent = Popup.Body,
		})
		Popup.Elements += 1
		Make("TextLabel", {
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 16),
			FontFace = Fonts.Medium,
			Text = "Key",
			TextSize = 12,
			TextColor3 = Colors.Text,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = KeyRow,
		})
		local KeyField: TextButton = Make("TextButton", {
			Name = "Field",
			AutoButtonColor = false,
			Text = "",
			BackgroundColor3 = Colors.Selected,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(0, 18),
			Size = UDim2.new(1, 0, 0, 26),
			Parent = KeyRow,
		})
		ChromeSurface(KeyField)
		local KeyFieldLabel: TextLabel = Make("TextLabel", {
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			FontFace = Fonts.Bold,
			Text = "",
			TextSize = 12,
			TextColor3 = Colors.Text,
			ZIndex = 3,
			Parent = KeyField,
		})

		local Listening = false
		local function RenderField()
			KeyFieldLabel.Text = if Listening then "Press a key..." else KeyName(Keybind.Key)
			Tween(KeyFieldLabel, ElementTween, { TextColor3 = if Listening then Colors.SubText else Colors.Text })
		end

		KeyField.Activated:Connect(function()
			if Listening then
				return
			end
			Listening = true
			RenderField()
			-- wait for the click that started listening to finish before capturing
			task.defer(function()
				local Capture
				Capture = UserInputService.InputBegan:Connect(function(Input: InputObject)
					local Type = Input.UserInputType
					local Key: EnumItem? = nil
					if Type == Enum.UserInputType.Keyboard then
						if Input.KeyCode == Enum.KeyCode.Escape then
							Key = Keybind.Key -- cancel
						elseif Input.KeyCode == Enum.KeyCode.Backspace or Input.KeyCode == Enum.KeyCode.Delete then
							Key = nil -- clear
						else
							Key = Input.KeyCode
						end
					elseif Type == Enum.UserInputType.MouseButton2 or Type == Enum.UserInputType.MouseButton3 then
						Key = Type
					else
						return
					end
					Capture:Disconnect()
					Keybind.Key = Key
					Listening = false
					RenderField()
					Notify()
				end)
			end)
		end)

		Popup.NoSave = true -- saved through the keybind flag instead
		local ModeDropdown = Popup:Dropdown("Mode", { Options = KeybindModes, Default = Keybind.Mode }, function(Mode: string)
			Keybind.Mode = Mode
			Notify()
			SetActive(Mode == "Always")
		end)

		Icon.MouseEnter:Connect(function()
			Tween(Icon, ElementTween, { ImageColor3 = Colors.Text })
		end)
		Icon.MouseLeave:Connect(function()
			if not Popup.IsOpen then
				Tween(Icon, ElementTween, { ImageColor3 = Colors.SubText })
			end
		end)
		Popup.OnClosed = function()
			Tween(Icon, ElementTween, { ImageColor3 = Colors.SubText })
		end
		Icon.Activated:Connect(function()
			Popup:SetOpen(not Popup.IsOpen)
		end)

		-- input handling
		local function Matches(Input: InputObject): boolean
			local Key = Keybind.Key
			if not Key then
				return false
			end
			if Key.EnumType == Enum.KeyCode then
				return Input.KeyCode == Key
			end
			return Input.UserInputType == Key
		end

		TrackConnection(UserInputService.InputBegan:Connect(function(Input: InputObject)
			if Listening or UserInputService:GetFocusedTextBox() or not Matches(Input) then
				return
			end
			if Keybind.Mode == "Hold" then
				SetActive(true)
			elseif Keybind.Mode == "Toggle" then
				SetActive(not Keybind.Active)
			end
		end))
		TrackConnection(UserInputService.InputEnded:Connect(function(Input: InputObject)
			if Keybind.Mode == "Hold" and Matches(Input) then
				SetActive(false)
			end
		end))

		function Keybind.SetKey(this, Key: EnumItem?)
			this.Key = Key
			RenderField()
			Notify()
		end

		function Keybind.SetMode(this, Mode: string)
			if table.find(KeybindModes, Mode) then
				ModeDropdown:Set(Mode)
			end
		end

		Register(nil, Name .. ".Keybind", function()
			local Key = Keybind.Key
			return {
				Key = if Key then Key.Name else nil,
				Type = if Key then tostring(Key.EnumType) else nil,
				Mode = Keybind.Mode,
			}
		end, function(Value)
			if type(Value) ~= "table" then
				return
			end
			local Key = nil
			if Value.Key then
				local Enum_ = if Value.Type == "UserInputType" then Enum.UserInputType else Enum.KeyCode
				local Ok, Item = pcall(function()
					return (Enum_ :: any)[Value.Key]
				end)
				Key = if Ok then Item else nil
			end
			Keybind:SetKey(Key)
			if type(Value.Mode) == "string" then
				Keybind:SetMode(Value.Mode)
			end
		end)

		if Window then
			table.insert(Window.Keybinds, Keybind)
		end
		RenderField()
		if Keybind.Mode == "Always" then
			SetActive(true)
		end
		Notify()
		return Keybind
	end

	-- Groupbox:Keybind("Name", { Default = Enum.KeyCode.X, Mode = "Hold" | "Toggle" | "Always" }, Callback?)
	-- standalone row: name, current key, keyboard icon in the switch position
	function GroupboxMethods.Keybind(self: Groupbox, Name: string, Config: KeybindOptions?, Callback: ((boolean) -> ())?)
		self.Elements += 1

		local Row: Frame = Make("Frame", {
			Name = Name,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 20),
			LayoutOrder = self.Elements,
			Parent = self.Body,
		})

		local Icon = KeybindIcon(Row)
		Icon.AnchorPoint = Vector2.new(1, 0.5)
		Icon.Position = UDim2.fromScale(1, 0.5)

		local KeyLabel: TextLabel = Make("TextLabel", {
			Name = "Key",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -22, 0, 0),
			Size = UDim2.new(0, 60, 1, 0),
			FontFace = Fonts.Medium,
			Text = "",
			TextSize = 12,
			TextColor3 = Colors.SubText,
			TextXAlignment = Enum.TextXAlignment.Right,
			Parent = Row,
		})

		Make("TextLabel", {
			Name = "Label",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, -86, 1, 0),
			FontFace = Fonts.Medium,
			Text = Name,
			TextSize = 12,
			TextColor3 = Colors.Text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = Row,
		})

		local Keybind = AttachKeybind(Icon, Name, Config, Callback)
		Keybind.Changed = function()
			KeyLabel.Text = "[" .. KeyName(Keybind.Key) .. "]"
			Tween(KeyLabel, ElementTween, { TextColor3 = if Keybind.Active then Colors.Text else Colors.SubText })
		end
		Keybind.Changed()
		return Keybind
	end

	-- Groupbox:Button("Name", Callback?) -> chrome button (no outline)
	function GroupboxMethods.Button(self: Groupbox, Name: string, Callback: (() -> ())?)
		self.Elements += 1

		local Button: TextButton = Make("TextButton", {
			Name = Name,
			AutoButtonColor = false,
			BackgroundColor3 = Colors.Selected,
			BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 0, 26),
			Text = "",
			LayoutOrder = self.Elements,
			Parent = self.Body,
		})
		Make("UICorner", { CornerRadius = UDim.new(0, Layout.TabRadius), Parent = Button })

		-- separate label so the button's gradient and flash never tint or hide the text
		local Label: TextLabel = Make("TextLabel", {
			Name = "Label",
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			FontFace = Fonts.Bold,
			Text = Name,
			TextSize = 12,
			TextColor3 = Colors.Text,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 2,
			Parent = Button,
		})

		-- clean chrome: a single soft fade from a lit top edge to a slightly deeper bottom
		Make("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(205, 205, 212)),
			Parent = Button,
		})

		local Idle = Colors.Selected
		local Hovered = Color3.fromRGB(60, 60, 66)
		local IsHovered = false
		local FlashToken = 0

		Button.MouseEnter:Connect(function()
			IsHovered = true
			if FlashToken == 0 then
				Tween(Button, ElementTween, { BackgroundColor3 = Hovered })
			end
		end)
		Button.MouseLeave:Connect(function()
			IsHovered = false
			if FlashToken == 0 then
				Tween(Button, ElementTween, { BackgroundColor3 = Idle })
			end
		end)

		-- click: flash the accent colour, then ease back
		Button.Activated:Connect(function()
			FlashToken += 1
			local Token = FlashToken

			Tween(Button, ClickFlashTween, { BackgroundColor3 = Colors.Accent })
			Tween(Label, ClickFlashTween, { TextColor3 = Colors.Window })

			task.delay(0.18, function()
				if Token ~= FlashToken then
					return
				end
				FlashToken = 0
				Tween(Button, ClickSettleTween, { BackgroundColor3 = if IsHovered then Hovered else Idle })
				Tween(Label, ClickSettleTween, { TextColor3 = Colors.Text })
			end)

			if Callback then
				task.spawn(Callback)
			end
		end)

		return { Name = Name, Instance = Button }
	end

	-- drag helper: calls OnMove with the pointer position as 0..1 inside Area while held
	local function DragArea(Area: GuiButton, OnMove: (Vector2) -> ())
		Area.InputBegan:Connect(function(Input: InputObject)
			local Type = Input.UserInputType
			if Type ~= Enum.UserInputType.MouseButton1 and Type ~= Enum.UserInputType.Touch then
				return
			end

			local function Update(Position: Vector3)
				local Relative = (Vector2.new(Position.X, Position.Y) - Area.AbsolutePosition) / Area.AbsoluteSize
				OnMove(Vector2.new(math.clamp(Relative.X, 0, 1), math.clamp(Relative.Y, 0, 1)))
			end
			Update(Input.Position)

			local Moved, Ended
			Moved = UserInputService.InputChanged:Connect(function(Change: InputObject)
				local ChangeType = Change.UserInputType
				if ChangeType == Enum.UserInputType.MouseMovement or ChangeType == Enum.UserInputType.Touch then
					Update(Change.Position)
				end
			end)
			Ended = UserInputService.InputEnded:Connect(function(End: InputObject)
				if End.UserInputType == Type then
					Moved:Disconnect()
					Ended:Disconnect()
				end
			end)
		end)
	end

	local function Corner(Parent: Instance, Radius: number)
		Make("UICorner", { CornerRadius = UDim.new(0, Radius), Parent = Parent })
	end

	-- swatch pill (same size/shape as a toggle switch) with a checker backdrop for alpha
	MakeSwatch = function(Parent: Instance): (ImageButton, Frame)
		local Checker = GetAsset("Checker")
		local Swatch: ImageButton = Make("ImageButton", {
			Name = "Swatch",
			AutoButtonColor = false,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(1, 0.5),
			Size = UDim2.fromOffset(SwitchSize.X, SwitchSize.Y),
			BackgroundColor3 = Colors.Window,
			BorderSizePixel = 0,
			Image = Checker or "",
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(8, 8),
			Parent = Parent,
		})
		Corner(Swatch, SwitchSize.Y)
		EdgeHighlight(Swatch, 0.88)

		local SwatchFill: Frame = Make("Frame", {
			Name = "Fill",
			Size = UDim2.fromScale(1, 1),
			BorderSizePixel = 0,
			Parent = Swatch,
		})
		Corner(SwatchFill, SwitchSize.Y)
		Glare(Swatch)
		return Swatch, SwatchFill
	end

	-- builds the HSV + alpha popup for a swatch and wires it up; returns the picker
	AttachColorPicker = function(
		Swatch: ImageButton,
		SwatchFill: Frame,
		Title: string,
		Default: Color3?,
		Callback: ((Color3, number) -> ())?,
		DefaultAlpha: number?
	)
		local Checker = GetAsset("Checker")
		local Popup = CreatePopup(Title, Swatch)
		local Inner = PopupWidth - 20
		local BarWidth = 12
		local Gap = 8
		local AreaSize = Inner - (BarWidth + Gap)

		-- layout: SV square with the hue bar on its right, alpha bar across the bottom
		local Picker: Frame = Make("Frame", {
			Name = "Picker",
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(Inner, AreaSize + Gap + BarWidth),
			LayoutOrder = 1,
			Parent = Popup.Body,
		})

		-- saturation / value area: hue base, white fade left->right, black fade top->bottom
		local Area: TextButton = Make("TextButton", {
			Name = "SV",
			AutoButtonColor = false,
			Text = "",
			Size = UDim2.fromOffset(AreaSize, AreaSize),
			BorderSizePixel = 0,
			Parent = Picker,
		})
		Corner(Area, 4)

		local White = Make("Frame", {
			Name = "Saturation",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderSizePixel = 0,
			Parent = Area,
		})
		Corner(White, 4)
		Make("UIGradient", {
			Transparency = NumberSequence.new(0, 1),
			Parent = White,
		})

		local Black = Make("Frame", {
			Name = "Value",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BorderSizePixel = 0,
			Parent = Area,
		})
		Corner(Black, 4)
		Make("UIGradient", {
			Rotation = 90,
			Transparency = NumberSequence.new(1, 0),
			Parent = Black,
		})

		local AreaCursor: Frame = Make("Frame", {
			Name = "Cursor",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(8, 8),
			BackgroundTransparency = 1,
			ZIndex = 3,
			Parent = Area,
		})
		Corner(AreaCursor, 4)
		Make("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 1.5, Parent = AreaCursor })

		-- bars share a handle style
		local function Bar(BarName: string, Position: UDim2, Size: UDim2): TextButton
			local Object: TextButton = Make("TextButton", {
				Name = BarName,
				AutoButtonColor = false,
				Text = "",
				Position = Position,
				Size = Size,
				BackgroundColor3 = Color3.new(1, 1, 1),
				BorderSizePixel = 0,
				Parent = Picker,
			})
			Corner(Object, 4)
			return Object
		end

		local function Handle(Parent: GuiObject, Horizontal: boolean): Frame
			local Object: Frame = Make("Frame", {
				Name = "Handle",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(if Horizontal then 0 else 0.5, if Horizontal then 0.5 else 0),
				Size = if Horizontal then UDim2.new(0, 4, 1, 4) else UDim2.new(1, 4, 0, 4),
				BackgroundColor3 = Color3.new(1, 1, 1),
				BorderSizePixel = 0,
				ZIndex = 3,
				Parent = Parent,
			})
			Corner(Object, 2)
			Make("UIStroke", { Color = Colors.Window, Thickness = 1, Parent = Object })
			return Object
		end

		local HueBar = Bar("Hue", UDim2.fromOffset(AreaSize + Gap, 0), UDim2.fromOffset(BarWidth, AreaSize))
		local HueKeys = {}
		for Index = 0, 6 do
			table.insert(HueKeys, ColorSequenceKeypoint.new(Index / 6, Color3.fromHSV(Index / 6 % 1, 1, 1)))
		end
		Make("UIGradient", { Rotation = 90, Color = ColorSequence.new(HueKeys), Parent = HueBar })
		local HueHandle = Handle(HueBar, false)

		-- alpha bar: checker backdrop with the current colour fading in left -> right
		local AlphaBar = Bar("Alpha", UDim2.fromOffset(0, AreaSize + Gap), UDim2.fromOffset(Inner, BarWidth))
		AlphaBar.BackgroundColor3 = Colors.Window
		if Checker then
			local Backdrop = Make("ImageLabel", {
				Name = "Checker",
				BackgroundTransparency = 1,
				Size = UDim2.fromScale(1, 1),
				Image = Checker,
				ScaleType = Enum.ScaleType.Tile,
				TileSize = UDim2.fromOffset(8, 8),
				Parent = AlphaBar,
			})
			Corner(Backdrop, 4)
		end
		local AlphaFill: Frame = Make("Frame", {
			Name = "Fill",
			Size = UDim2.fromScale(1, 1),
			BorderSizePixel = 0,
			Parent = AlphaBar,
		})
		Corner(AlphaFill, 4)
		Make("UIGradient", { Transparency = NumberSequence.new(1, 0), Parent = AlphaFill })
		local AlphaHandle = Handle(AlphaBar, true)

		-- state ---------------------------------------------------------------
		local Start = Default or Color3.new(1, 1, 1)
		local Hue, Saturation, Value = Start:ToHSV()
		local Picker_ = {
			Value = Start,
			Alpha = math.clamp(DefaultAlpha or 1, 0, 1),
			Callback = Callback,
			Popup = Popup,
		}

		local function Render()
			local Color = Color3.fromHSV(Hue, Saturation, Value)
			Picker_.Value = Color

			Area.BackgroundColor3 = Color3.fromHSV(Hue, 1, 1)
			AreaCursor.Position = UDim2.fromScale(Saturation, 1 - Value)
			HueHandle.Position = UDim2.fromScale(0.5, Hue)
			AlphaFill.BackgroundColor3 = Color
			AlphaHandle.Position = UDim2.fromScale(Picker_.Alpha, 0.5)

			SwatchFill.BackgroundColor3 = Color
			SwatchFill.BackgroundTransparency = 1 - Picker_.Alpha
		end

		local function Changed()
			Render()
			if Picker_.Callback then
				task.spawn(Picker_.Callback, Picker_.Value, Picker_.Alpha)
			end
		end

		function Picker_.Set(this, Color: Color3, Alpha: number?)
			Hue, Saturation, Value = Color:ToHSV()
			if Alpha then
				this.Alpha = math.clamp(Alpha, 0, 1)
			end
			Changed()
		end

		DragArea(Area, function(Point: Vector2)
			Saturation, Value = Point.X, 1 - Point.Y
			Changed()
		end)
		DragArea(HueBar, function(Point: Vector2)
			Hue = math.min(Point.Y, 0.9999)
			Changed()
		end)
		DragArea(AlphaBar, function(Point: Vector2)
			Picker_.Alpha = Point.X
			Changed()
		end)

		Swatch.Activated:Connect(function()
			Popup:SetOpen(not Popup.IsOpen)
		end)

		Render()
		return Picker_
	end

	-- Groupbox:ColorPicker("Name", Default?, Callback?, DefaultAlpha?) -> picker with :Set(Color, Alpha?)
	-- the swatch matches a toggle switch exactly; clicking opens an HSV + alpha popup
	function GroupboxMethods.ColorPicker(
		self: Groupbox,
		Name: string,
		Default: Color3?,
		Callback: ((Color3, number) -> ())?,
		DefaultAlpha: number?
	)
		self.Elements += 1

		local Row: Frame = Make("Frame", {
			Name = Name,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 20),
			LayoutOrder = self.Elements,
			Parent = self.Body,
		})

		Make("TextLabel", {
			Name = "Label",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, -(SwitchSize.X + 8), 1, 0),
			FontFace = Fonts.Medium,
			Text = Name,
			TextSize = 12,
			TextColor3 = Colors.Text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = Row,
		})

		local Swatch, SwatchFill = MakeSwatch(Row)
		return RegisterPicker(self, Name, AttachColorPicker(Swatch, SwatchFill, Name, Default, Callback, DefaultAlpha))
	end

	type SliderOptions = {
		Min: number?,
		Max: number?,
		Default: number?,
		Increment: number?,
		Suffix: string?,
	}

	-- Groupbox:Slider("Name", { Min, Max, Default, Increment, Suffix }, Callback?) -> slider with :Set(Value)
	function GroupboxMethods.Slider(self: Groupbox, Name: string, Options: SliderOptions?, Callback: ((number) -> ())?)
		self.Elements += 1
		local Config = Options or {}
		local Min = Config.Min or 0
		local Max = Config.Max or 100
		local Increment = Config.Increment or 1
		local Suffix = Config.Suffix or ""

		local Row: Frame = Make("Frame", {
			Name = Name,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 30),
			LayoutOrder = self.Elements,
			Parent = self.Body,
		})

		Make("TextLabel", {
			Name = "Label",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, -60, 0, 16),
			FontFace = Fonts.Medium,
			Text = Name,
			TextSize = 12,
			TextColor3 = Colors.Text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = Row,
		})

		local ValueLabel: TextLabel = Make("TextLabel", {
			Name = "Value",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.fromOffset(60, 16),
			FontFace = Fonts.Medium,
			Text = "",
			TextSize = 12,
			TextColor3 = Colors.SubText,
			TextXAlignment = Enum.TextXAlignment.Right,
			Parent = Row,
		})

		-- invisible hit area makes the thin track easy to grab
		local Hit: TextButton = Make("TextButton", {
			Name = "Hit",
			AutoButtonColor = false,
			Text = "",
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(0, 16),
			Size = UDim2.new(1, 0, 0, 14),
			Parent = Row,
		})

		local Track: Frame = Make("Frame", {
			Name = "Track",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0, 0.5),
			Size = UDim2.new(1, 0, 0, SliderHeight),
			BackgroundColor3 = Colors.Window,
			BorderSizePixel = 0,
			Parent = Hit,
		})
		Make("UICorner", { CornerRadius = UDim.new(1, 0), Parent = Track })
		EdgeHighlight(Track, 0.9)

		local Fill: Frame = Make("Frame", {
			Name = "Fill",
			Size = UDim2.fromScale(0, 1),
			BackgroundColor3 = Colors.Text,
			BorderSizePixel = 0,
			Parent = Track,
		})
		Make("UICorner", { CornerRadius = UDim.new(1, 0), Parent = Fill })
		Make("UIGradient", {
			Color = ColorSequence.new(Color3.fromRGB(170, 170, 178), Color3.fromRGB(255, 255, 255)),
			Parent = Fill,
		})
		Glare(Track)

		local Slider = { Value = Min, Callback = Callback }

		local function Format(Value: number): string
			local Decimals = 0
			local Step = Increment
			while Step < 1 and Decimals < 4 do
				Step *= 10
				Decimals += 1
			end
			return string.format("%." .. Decimals .. "f", Value) .. Suffix
		end

		local function Render(Instant: boolean)
			local Alpha = if Max > Min then (Slider.Value - Min) / (Max - Min) else 0
			local Info = if Instant then TweenInfo.new(0) else SliderTween
			Tween(Fill, Info, { Size = UDim2.fromScale(Alpha, 1) })
			ValueLabel.Text = Format(Slider.Value)
		end

		function Slider.Set(this, Value: number)
			local Snapped = math.clamp(math.round((Value - Min) / Increment) * Increment + Min, Min, Max)
			if this.Value == Snapped then
				return
			end
			this.Value = Snapped
			Render(false)
			if this.Callback then
				task.spawn(this.Callback, Snapped)
			end
		end

		local function SetFromX(X: number)
			local Alpha = math.clamp((X - Track.AbsolutePosition.X) / Track.AbsoluteSize.X, 0, 1)
			Slider:Set(Min + (Max - Min) * Alpha)
		end

		-- dragging: listeners only exist while the mouse is held
		Hit.InputBegan:Connect(function(Input: InputObject)
			local Type = Input.UserInputType
			if Type ~= Enum.UserInputType.MouseButton1 and Type ~= Enum.UserInputType.Touch then
				return
			end
			SetFromX(Input.Position.X)
			Tween(ValueLabel, SliderTween, { TextColor3 = Colors.Text })

			local Moved, Ended
			Moved = UserInputService.InputChanged:Connect(function(Change: InputObject)
				local ChangeType = Change.UserInputType
				if ChangeType == Enum.UserInputType.MouseMovement or ChangeType == Enum.UserInputType.Touch then
					SetFromX(Change.Position.X)
				end
			end)
			Ended = UserInputService.InputEnded:Connect(function(End: InputObject)
				if End.UserInputType == Type then
					Moved:Disconnect()
					Ended:Disconnect()
					Tween(ValueLabel, SliderTween, { TextColor3 = Colors.SubText })
				end
			end)
		end)

		Slider.Value = math.clamp(Config.Default or Min, Min, Max)
		Render(true)
		if not Config.NoSave then
			Register(self, Name, function()
				return Slider.Value
			end, function(Value)
				if type(Value) == "number" then
					Slider:Set(Value)
				end
			end)
		end
		return Slider
	end

	-- groupbox header pattern: fine diagonal stripes tiled across the whole header,
	-- brightest on the right and softening toward the title
	local HeaderPatternImage: string? = nil
	local HeaderPatternLoaded = false

	local function HeaderPattern(Parent: GuiObject, Height: number)
		if not HeaderPatternLoaded then
			HeaderPatternLoaded = true
			HeaderPatternImage = GetAsset("HeaderPattern")
		end
		if not HeaderPatternImage then
			return
		end

		-- clip frame keeps the pattern above the divider; the image is taller than the
		-- header so its rounded bottom corners are clipped and only the top ones show
		local Clip: Frame = Make("Frame", {
			Name = "Pattern",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, Height),
			ClipsDescendants = true,
			ZIndex = 0,
			Parent = Parent,
		})
		local Image: ImageLabel = Make("ImageLabel", {
			Name = "Stripes",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, Height + Layout.TabRadius * 2),
			Image = HeaderPatternImage,
			ImageColor3 = Color3.new(1, 1, 1),
			ImageTransparency = 0.93,
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(12, 12),
			ZIndex = 0,
			Parent = Clip,
		})
		Make("UICorner", { CornerRadius = UDim.new(0, Layout.TabRadius), Parent = Image })
		Make("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.55),
				NumberSequenceKeypoint.new(1, 0),
			}),
			Parent = Image,
		})
	end

	local TabMethods = {}
	TabMethods.__index = TabMethods

	-- Tab:Groupbox("Name", "Left" | "Right") -> groupbox whose .Body holds elements
	function TabMethods.Groupbox(self: Tab, Name: string, Side: string?): Groupbox
		local Column = self.Columns[Side or "Left"] or self.Columns.Left

		local Box: Frame = Make("Frame", {
			Name = Name,
			BackgroundColor3 = Colors.Groupbox,
			BorderSizePixel = 0,
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			LayoutOrder = #self.Groupboxes + 1,
			Parent = Column,
		})
		PanelStyle(Box, Layout.TabRadius)

		Make("TextLabel", {
			Name = "Title",
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(10, 0),
			Size = UDim2.new(1, -20, 0, GroupboxHeaderHeight),
			FontFace = Fonts.Bold,
			Text = Name,
			TextSize = 12,
			TextColor3 = Colors.Text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = Box,
		})

		HeaderPattern(Box, GroupboxHeaderHeight)

		Make("Frame", {
			Name = "Divider",
			Position = UDim2.fromOffset(0, GroupboxHeaderHeight),
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 0.94,
			BorderSizePixel = 0,
			Parent = Box,
		})

		local Body: Frame = Make("Frame", {
			Name = "Body",
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(0, GroupboxHeaderHeight + 1),
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			Parent = Box,
		})
		Make("UIPadding", {
			PaddingTop = UDim.new(0, 8),
			PaddingBottom = UDim.new(0, 8),
			PaddingLeft = UDim.new(0, 10),
			PaddingRight = UDim.new(0, 10),
			Parent = Body,
		})
		Make("UIListLayout", {
			Padding = UDim.new(0, 6),
			SortOrder = Enum.SortOrder.LayoutOrder,
			Parent = Body,
		})

		local Groupbox: Groupbox = setmetatable({
			Name = Name,
			Frame = Box,
			Body = Body,
			Elements = 0,
		}, GroupboxMethods) :: any
		table.insert(self.Groupboxes, Groupbox)
		return Groupbox
	end

	-- Window:Tab("Name", Icon?) -> Icon is an asset key; defaults to "TabIcon" .. Name if one exists
	function Library.Tab(self, Name: string, IconKey: string?): Tab
		local Index = #self.Tabs + 1

		local Button: TextButton = Make("TextButton", {
			Name = Name,
			AutoButtonColor = false,
			Text = "",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 0, Layout.TabHeight),
			LayoutOrder = Index,
			Parent = self.TabList,
		})

		-- faint pill that previews the selector on hover
		local Hover: Frame = Make("Frame", {
			Name = "Hover",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Colors.Selected,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Parent = Button,
		})
		Make("UICorner", { CornerRadius = UDim.new(0, Layout.TabRadius), Parent = Hover })

		local Key = IconKey or ("TabIcon" .. Name)
		local IconImage = GetAsset(Key)
		local GlowImage = GetAsset(Key .. "Glow")
		local Icon: ImageLabel? = nil
		local Glow: ImageLabel? = nil
		local LabelX = 12
		if IconImage then
			local IconCenter = UDim2.new(0, 8 + TabIconSize / 2, 0.5, 0)

			-- soft halo behind the icon, faded in on hover/selection
			if GlowImage then
				Glow = Make("ImageLabel", {
					Name = "Glow",
					BackgroundTransparency = 1,
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = IconCenter,
					Size = UDim2.fromOffset(TabIconSize * 1.5, TabIconSize * 1.5),
					Image = GlowImage,
					ImageColor3 = Colors.Text,
					ImageTransparency = 1,
					Parent = Button,
				})
			end

			Icon = Make("ImageLabel", {
				Name = "Icon",
				BackgroundTransparency = 1,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = IconCenter,
				Size = UDim2.fromOffset(TabIconSize, TabIconSize),
				Image = IconImage,
				ImageColor3 = Colors.SubText,
				Parent = Button,
			})
			-- chrome sheen across the icon
			Make("UIGradient", {
				Rotation = 90,
				Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
					ColorSequenceKeypoint.new(0.55, Color3.fromRGB(225, 225, 232)),
					ColorSequenceKeypoint.new(1, Color3.fromRGB(175, 175, 185)),
				}),
				Parent = Icon,
			})
			LabelX = 8 + TabIconSize + 8
		end

		local Label: TextLabel = Make("TextLabel", {
			Name = "Label",
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(LabelX, 0),
			Size = UDim2.new(1, -(LabelX + 4), 1, 0),
			FontFace = Fonts.Bold,
			Text = Name,
			TextSize = 13,
			TextColor3 = Colors.SubText,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = Button,
		})

		-- active-only text effect: faint soft glow around the glyphs + light chrome sheen
		local TextGlow: UIStroke = Make("UIStroke", {
			Color = Colors.Text,
			Thickness = 2,
			Transparency = 1,
			Parent = Label,
		})
		local TextSheen: UIGradient = Make("UIGradient", {
			Rotation = 90,
			Enabled = false,
			Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(212, 212, 220)),
			Parent = Label,
		})

		-- page = fade group + scrolling container for elements
		local Page: CanvasGroup = Make("CanvasGroup", {
			Name = Name,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Size = UDim2.fromScale(1, 1),
			GroupTransparency = 1,
			Visible = false,
			Parent = self.Content,
		})

		local Container: ScrollingFrame = Make("ScrollingFrame", {
			Name = "Container",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Size = UDim2.fromScale(1, 1),
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollBarThickness = 2,
			ScrollBarImageColor3 = Colors.SubText,
			Parent = Page,
		})
		-- two columns that groupboxes stack into, inset from every edge by ColumnGap
		-- (explicit offsets: a ScrollingFrame's UIPadding doesn't shrink scale-sized children)
		local function Column(ColumnName: string, X: number): Frame
			local Object: Frame = Make("Frame", {
				Name = ColumnName,
				BackgroundTransparency = 1,
				Position = UDim2.new(X, if X > 0 then ColumnGap / 2 else ColumnGap, 0, ColumnGap),
				Size = UDim2.new(0.5, -ColumnGap * 1.5, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				Parent = Container,
			})
			-- bottom breathing room so the last groupbox never sits on the edge when scrolled
			Make("UIPadding", { PaddingBottom = UDim.new(0, ColumnGap), Parent = Object })
			Make("UIListLayout", {
				Padding = UDim.new(0, ColumnGap),
				SortOrder = Enum.SortOrder.LayoutOrder,
				Parent = Object,
			})
			return Object
		end

		local Tab: Tab = setmetatable({
			Name = Name,
			Index = Index,
			Button = Button,
			Label = Label,
			Icon = Icon,
			Glow = Glow,
			TextGlow = TextGlow,
			TextSheen = TextSheen,
			Page = Page,
			Container = Container,
			Columns = {
				Left = Column("Left", 0),
				Right = Column("Right", 0.5),
			},
			Groupboxes = {},
		}, TabMethods) :: any
		table.insert(self.Tabs, Tab)

		Button.MouseEnter:Connect(function()
			if self.ActiveTab ~= Tab then
				TintTab(Tab, Colors.Text, 0.88)
				Tween(Hover, FastTween, { BackgroundTransparency = 0.6 })
			end
		end)
		Button.MouseLeave:Connect(function()
			Tween(Hover, FastTween, { BackgroundTransparency = 1 })
			if self.ActiveTab ~= Tab then
				TintTab(Tab, Colors.SubText, 1)
			end
		end)
		Button.Activated:Connect(function()
			-- the sliding selector takes over from the hover pill
			Tween(Hover, FastTween, { BackgroundTransparency = 1 })
			self:SelectTab(Tab)
		end)

		if not self.ActiveTab then
			self:SelectTab(Tab)
		end

		return Tab
	end

	-- overlays (watermark, keybind list) live in their own ScreenGui so they stay
	-- visible while the menu is hidden
	local function OverlayGui(self): ScreenGui
		if not self.Overlay then
			self.Overlay = Make("ScreenGui", {
				Name = "SpectralOverlay",
				ResetOnSpawn = false,
				ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
				IgnoreGuiInset = true,
				DisplayOrder = 10,
			})
			self.Overlay.Parent = self.Gui.Parent
		end
		return self.Overlay
	end

	-- overlay windows share the main window's look: a dark rounded frame with the same
	-- diagonal glare, holding stacked panel containers (same colour, sheen and edge light)
	local OverlayGap = 6

	local function OverlayFrame(Name: string, Parent: Instance): Frame
		local Frame: Frame = Make("Frame", {
			Name = Name,
			BackgroundColor3 = Colors.Window,
			BorderSizePixel = 0,
			AutomaticSize = Enum.AutomaticSize.XY,
			Parent = Parent,
		})
		Make("UICorner", { CornerRadius = UDim.new(0, Layout.Radius), Parent = Frame })
		Make("UIGradient", {
			Rotation = 55,
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
				ColorSequenceKeypoint.new(0.5, Color3.fromRGB(215, 215, 220)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(190, 190, 196)),
			}),
			Parent = Frame,
		})
		Make("UIPadding", {
			PaddingTop = UDim.new(0, OverlayGap),
			PaddingBottom = UDim.new(0, OverlayGap),
			PaddingLeft = UDim.new(0, OverlayGap),
			PaddingRight = UDim.new(0, OverlayGap),
			Parent = Frame,
		})
		Make("UIListLayout", {
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, OverlayGap),
			Parent = Frame,
		})
		return Frame
	end

	local function OverlayContainer(Name: string, Parent: Instance, Order: number, Width: number?): Frame
		local Container: Frame = Make("Frame", {
			Name = Name,
			BackgroundColor3 = Colors.Panel,
			BorderSizePixel = 0,
			Size = UDim2.fromOffset(Width or 0, 0),
			AutomaticSize = if Width then Enum.AutomaticSize.Y else Enum.AutomaticSize.XY,
			LayoutOrder = Order,
			Parent = Parent,
		})
		PanelStyle(Container, Layout.PanelRadius)
		return Container
	end

	-- drag any overlay panel by itself
	local function MakeDraggable(self, Panel: GuiObject)
		Panel.Active = true
		table.insert(self.Connections, Panel.InputBegan:Connect(function(Input: InputObject)
			if Input.UserInputType ~= Enum.UserInputType.MouseButton1 and Input.UserInputType ~= Enum.UserInputType.Touch then
				return
			end
			local Start = Vector2.new(Input.Position.X, Input.Position.Y)
			local Origin = Panel.Position
			local Moved, Ended
			Moved = UserInputService.InputChanged:Connect(function(Change: InputObject)
				if Change.UserInputType == Enum.UserInputType.MouseMovement or Change.UserInputType == Enum.UserInputType.Touch then
					local Delta = Vector2.new(Change.Position.X, Change.Position.Y) - Start
					Panel.Position = UDim2.new(Origin.X.Scale, Origin.X.Offset + Delta.X, Origin.Y.Scale, Origin.Y.Offset + Delta.Y)
				end
			end)
			Ended = UserInputService.InputEnded:Connect(function(End: InputObject)
				if End.UserInputType == Input.UserInputType then
					Moved:Disconnect()
					Ended:Disconnect()
				end
			end)
		end))
	end

	-- Window:SetWatermark(Enabled): logo + "Spectral | name | fps | ping | time" in the top right
	function Library.SetWatermark(self, Enabled: boolean)
		if not self.Watermark then
			local Frame = OverlayFrame("Watermark", OverlayGui(self))
			Frame.AnchorPoint = Vector2.new(1, 0)
			Frame.Position = UDim2.new(1, -12, 0, 12)

			local Container = OverlayContainer("Content", Frame, 0)
			Make("UIPadding", {
				PaddingLeft = UDim.new(0, 8),
				PaddingRight = UDim.new(0, 10),
				PaddingTop = UDim.new(0, 4),
				PaddingBottom = UDim.new(0, 4),
				Parent = Container,
			})
			Make("UIListLayout", {
				FillDirection = Enum.FillDirection.Horizontal,
				VerticalAlignment = Enum.VerticalAlignment.Center,
				SortOrder = Enum.SortOrder.LayoutOrder,
				Padding = UDim.new(0, 8),
				Parent = Container,
			})

			local LogoImage = GetAsset("SpectralLogo")
			if LogoImage then
				Make("ImageLabel", {
					Name = "Logo",
					BackgroundTransparency = 1,
					Size = UDim2.fromOffset(24, 24),
					Image = LogoImage,
					ImageColor3 = Color3.new(1, 1, 1),
					LayoutOrder = 0,
					Parent = Container,
				})
			end

			local Text: TextLabel = Make("TextLabel", {
				Name = "Text",
				BackgroundTransparency = 1,
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 24),
				FontFace = Fonts.Bold,
				RichText = true,
				Text = "Spectral",
				TextSize = 12,
				TextColor3 = Colors.Text,
				LayoutOrder = 1,
				Parent = Container,
			})
			MakeDraggable(self, Frame)

			local LocalPlayer = Players.LocalPlayer
			local Frames, Elapsed = 0, 0
			local Sub = string.format('<font color="#%s">', Colors.SubText:ToHex())
			table.insert(self.Connections, RunService.Heartbeat:Connect(function(DeltaTime: number)
				Frames += 1
				Elapsed += DeltaTime
				if Elapsed < 0.5 then
					return
				end
				local Fps = math.round(Frames / Elapsed)
				Frames, Elapsed = 0, 0
				local Ping = math.round(LocalPlayer:GetNetworkPing() * 1000)
				Text.Text = string.format(
					"Spectral %s|</font> %s %s|</font> %d fps %s|</font> %d ms %s|</font> %s",
					Sub, LocalPlayer.DisplayName, Sub, Fps, Sub, Ping, Sub, os.date("%H:%M")
				)
			end))
			self.Watermark = Frame
		end
		self.Watermark.Visible = Enabled
	end

	local KeybindListWidth = 200

	-- Window:SetKeybindList(Enabled): header container with a centred title, then a
	-- container listing every keybind (name on the left, state on the right)
	function Library.SetKeybindList(self, Enabled: boolean)
		if not self.KeybindList then
			local Frame = OverlayFrame("Keybinds", OverlayGui(self))
			Frame.Position = UDim2.new(0, 12, 0.4, 0)

			local Header = OverlayContainer("Header", Frame, 0, KeybindListWidth)
			Header.AutomaticSize = Enum.AutomaticSize.None
			Header.Size = UDim2.fromOffset(KeybindListWidth, 28)
			Make("TextLabel", {
				Name = "Title",
				BackgroundTransparency = 1,
				Size = UDim2.fromScale(1, 1),
				FontFace = Fonts.Bold,
				Text = "Keybinds",
				TextSize = 13,
				TextColor3 = Colors.Text,
				TextXAlignment = Enum.TextXAlignment.Center,
				Parent = Header,
			})

			local Body = OverlayContainer("Body", Frame, 1, KeybindListWidth)
			Make("UIPadding", {
				PaddingTop = UDim.new(0, 6),
				PaddingBottom = UDim.new(0, 6),
				PaddingLeft = UDim.new(0, 10),
				PaddingRight = UDim.new(0, 10),
				Parent = Body,
			})
			Make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2), Parent = Body })

			MakeDraggable(self, Frame)
			self.KeybindList = Frame
			self.KeybindRows = Body
			self:RefreshKeybinds()
		end
		self.KeybindList.Visible = Enabled
	end

	local KeybindStates = { Hold = "Held", Toggle = "Toggled", Always = "Always" }

	function Library.RefreshKeybinds(self)
		local Rows = self.KeybindRows
		if not Rows then
			return
		end
		for _, Child in Rows:GetChildren() do
			if Child:IsA("GuiObject") then
				Child:Destroy()
			end
		end

		if #self.Keybinds == 0 then
			Make("TextLabel", {
				Name = "Empty",
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 0, 20),
				FontFace = Fonts.Medium,
				Text = "No keybinds",
				TextSize = 12,
				TextColor3 = Colors.SubText,
				Parent = Rows,
			})
			return
		end

		for Index, Keybind in self.Keybinds do
			local Active = Keybind.Active
			local Color = if Active then Colors.Text else Colors.SubText
			local Row = Make("Frame", {
				Name = Keybind.Name,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 0, 20),
				LayoutOrder = Index,
				Parent = Rows,
			})
			Make("TextLabel", {
				Name = "Name",
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -80, 1, 0),
				FontFace = if Active then Fonts.Bold else Fonts.Medium,
				Text = Keybind.Name,
				TextSize = 12,
				TextColor3 = Color,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				Parent = Row,
			})
			-- active: what it's doing ([Held] / [Toggled] / [Always]); idle: its key
			Make("TextLabel", {
				Name = "State",
				BackgroundTransparency = 1,
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.fromScale(1, 0),
				Size = UDim2.new(0, 80, 1, 0),
				FontFace = if Active then Fonts.Bold else Fonts.Medium,
				Text = "[" .. (if Active then KeybindStates[Keybind.Mode] or Keybind.Mode else KeyName(Keybind.Key)) .. "]",
				TextSize = 12,
				TextColor3 = Color,
				TextXAlignment = Enum.TextXAlignment.Right,
				Parent = Row,
			})
		end
	end

	-- configs: spectralscripts/games/<Game>/<Name>.json
	local function SafeName(Name: string): string
		return (Name:gsub("[^%w%s%-_]", ""):gsub("^%s+", ""):gsub("%s+$", ""))
	end

	function Library.SetConfigFolder(self, Game: string)
		self.ConfigFolder = GameFolder .. "/" .. SafeName(Game)
		EnsureFolder(self.ConfigFolder)
	end

	local function ConfigPath(self, Name: string): string?
		local Clean = SafeName(Name)
		if Clean == "" or not self.ConfigFolder then
			return nil
		end
		return self.ConfigFolder .. "/" .. Clean .. ".json"
	end

	function Library.ListConfigs(self): { string }
		local Names = {}
		if not (self.ConfigFolder and listfiles and isfolder and isfolder(self.ConfigFolder)) then
			return Names
		end
		for _, Path in listfiles(self.ConfigFolder) do
			local Name = Path:gsub("\\", "/"):match("([^/]+)%.json$")
			if Name then
				table.insert(Names, Name)
			end
		end
		table.sort(Names, function(A, B)
			return A:lower() < B:lower()
		end)
		return Names
	end

	function Library.SaveConfig(self, Name: string): (boolean, string?)
		local Path = ConfigPath(self, Name)
		if not Path or not writefile then
			return false, "invalid name"
		end
		local Data = {}
		for Key, Flag in self.Flags do
			local Ok, Value = pcall(Flag.Save)
			if Ok and Value ~= nil then
				Data[Key] = Value
			end
		end
		local Ok, Encoded = pcall(HttpService.JSONEncode, HttpService, Data)
		if not Ok then
			return false, "could not encode"
		end
		writefile(Path, Encoded)
		return true
	end

	-- Create only writes a new config; it won't overwrite an existing one
	function Library.CreateConfig(self, Name: string): (boolean, string?)
		local Path = ConfigPath(self, Name)
		if not Path then
			return false, "invalid name"
		end
		if isfile and isfile(Path) then
			return false, "already exists"
		end
		return self:SaveConfig(Name)
	end

	function Library.LoadConfig(self, Name: string): (boolean, string?)
		local Path = ConfigPath(self, Name)
		if not Path or not (isfile and readfile) or not isfile(Path) then
			return false, "not found"
		end
		local Ok, Data = pcall(HttpService.JSONDecode, HttpService, readfile(Path))
		if not Ok or type(Data) ~= "table" then
			return false, "corrupt"
		end
		for Key, Value in Data do
			local Flag = self.Flags[Key]
			if Flag then
				pcall(Flag.Load, Value)
			end
		end
		return true
	end

	function Library.DeleteConfig(self, Name: string): (boolean, string?)
		local Path = ConfigPath(self, Name)
		if not Path or not (isfile and delfile) or not isfile(Path) then
			return false, "not found"
		end
		delfile(Path)
		return true
	end

	-- Window:SettingsTab(GameName) -> builds the Settings tab:
	-- left: config list | right: config name + Create/Save/Load/Refresh/Delete, then menu options
	function Library.SettingsTab(self, Game: string)
		self:SetConfigFolder(Game)
		local Tab = self:Tab("Settings")

		local ListBox = Tab:Groupbox("Configs", "Left")
		ListBox.NoSave = true
		local ConfigBox = Tab:Groupbox("Config", "Right")
		ConfigBox.NoSave = true
		local MenuBox = Tab:Groupbox("Menu", "Right")

		local NameField
		local List = ListBox:List({ Height = 260, Empty = "No configs yet" }, function(Name: string?)
			if Name then
				NameField:Set(Name)
			end
		end)
		NameField = ConfigBox:Textbox("Name", { Placeholder = "config name" })

		local function Refresh()
			List:SetOptions(self:ListConfigs())
		end

		local function Status(Message: string)
			print("[Spectral] " .. Message)
		end

		local function Selected(): string?
			local Name = SafeName(NameField.Value)
			return if Name ~= "" then Name else List.Value
		end

		ConfigBox:Button("Create", function()
			local Name = Selected()
			if not Name then
				return Status("enter a config name first")
			end
			local Ok, Problem = self:CreateConfig(Name)
			Status(if Ok then "created " .. Name else "create failed: " .. tostring(Problem))
			Refresh()
			List:Set(Name)
		end)
		ConfigBox:Button("Save", function()
			local Name = Selected()
			if not Name then
				return Status("pick or name a config first")
			end
			local Ok, Problem = self:SaveConfig(Name)
			Status(if Ok then "saved " .. Name else "save failed: " .. tostring(Problem))
			Refresh()
			List:Set(Name)
		end)
		ConfigBox:Button("Load", function()
			local Name = Selected()
			if not Name then
				return Status("pick a config first")
			end
			local Ok, Problem = self:LoadConfig(Name)
			Status(if Ok then "loaded " .. Name else "load failed: " .. tostring(Problem))
		end)
		ConfigBox:Button("Refresh", Refresh)
		ConfigBox:Button("Delete", function()
			local Name = Selected()
			if not Name then
				return Status("pick a config first")
			end
			local Ok, Problem = self:DeleteConfig(Name)
			Status(if Ok then "deleted " .. Name else "delete failed: " .. tostring(Problem))
			NameField:Set("")
			Refresh()
		end)

		MenuBox:Toggle("Watermark", true, function(Value)
			self:SetWatermark(Value)
		end)
		MenuBox:Toggle("Keybind List", true, function(Value)
			self:SetKeybindList(Value)
		end)
		self:SetWatermark(true)
		self:SetKeybindList(true)
		MenuBox:Button("Unload", function()
			self:Destroy()
		end)

		Refresh()
		return Tab
	end

	function Library.Destroy(self)
		for _, Connection in self.Connections do
			Connection:Disconnect()
		end
		table.clear(self.Connections)
		if self.Overlay then
			self.Overlay:Destroy()
		end
		if self.Gui then
			self.Gui:Destroy()
		end
		if Env[EnvKey] == self then
			Env[EnvKey] = nil
		end
	end
end

return Library
