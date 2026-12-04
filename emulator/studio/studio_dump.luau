local rs = game:GetService("ReflectionService")
local n = 0

local function rest()
	n += 1

	if n % 40 == 0 then
		task.wait()
	end
end

local function emit(...)
	print("@@T " .. table.concat({ ... }, "\t"))
	rest()
end

print("@@BEGIN emu_methods")

for _, c in ipairs(rs:GetClasses()) do
	for _, m in ipairs(rs:GetMethodsOfClass(c.Name)) do
		if m.Owner == c.Name then
			local keys = {}

			for k, v in pairs(m.Permits or {}) do
				keys[#keys + 1] = k .. "=" .. (tostring(v):gsub("%s+", " "))
			end

			table.sort(keys)
			emit("method", c.Name, m.Name, table.concat(keys, ";"))
		end
	end
end

print("@@END emu_methods")
task.wait()

local classes = {
	"Accessory",
	"Actor",
	"AlignOrientation",
	"AlignPosition",
	"AngularVelocity",
	"Animation",
	"AnimationController",
	"Animator",
	"ArcHandles",
	"Atmosphere",
	"Attachment",
	"BallSocketConstraint",
	"Beam",
	"BillboardGui",
	"BinaryStringValue",
	"BindableEvent",
	"BindableFunction",
	"BlockMesh",
	"BloomEffect",
	"BlurEffect",
	"BodyAngularVelocity",
	"BodyColors",
	"BodyForce",
	"BodyGyro",
	"BodyPosition",
	"BodyVelocity",
	"BoolValue",
	"BoxHandleAdornment",
	"BrickColorValue",
	"CFrameValue",
	"Camera",
	"CanvasGroup",
	"CharacterMesh",
	"ChorusSoundEffect",
	"ClickDetector",
	"Clouds",
	"Color3Value",
	"ColorCorrectionEffect",
	"CompressorSoundEffect",
	"ConeHandleAdornment",
	"Configuration",
	"CornerWedgePart",
	"CylinderHandleAdornment",
	"CylindricalConstraint",
	"Decal",
	"DepthOfFieldEffect",
	"Dialog",
	"DialogChoice",
	"DistortionSoundEffect",
	"EchoSoundEffect",
	"EqualizerSoundEffect",
	"Explosion",
	"FileMesh",
	"Fire",
	"FlangeSoundEffect",
	"Folder",
	"ForceField",
	"Frame",
	"Handles",
	"Highlight",
	"HingeConstraint",
	"Humanoid",
	"HumanoidDescription",
	"ImageButton",
	"ImageHandleAdornment",
	"ImageLabel",
	"IntValue",
	"LineForce",
	"LineHandleAdornment",
	"LinearVelocity",
	"LocalScript",
	"ManualWeld",
	"MeshPart",
	"Model",
	"ModuleScript",
	"Motor",
	"Motor6D",
	"NoCollisionConstraint",
	"NumberValue",
	"ObjectValue",
	"Pants",
	"Part",
	"ParticleEmitter",
	"Path2D",
	"PitchShiftSoundEffect",
	"PointLight",
	"PrismaticConstraint",
	"ProximityPrompt",
	"RayValue",
	"RemoteEvent",
	"RemoteFunction",
	"ReverbSoundEffect",
	"RigidConstraint",
	"RocketPropulsion",
	"RodConstraint",
	"RopeConstraint",
	"ScreenGui",
	"Script",
	"ScrollingFrame",
	"Seat",
	"SelectionBox",
	"SelectionSphere",
	"Shirt",
	"ShirtGraphic",
	"Sky",
	"Smoke",
	"Snap",
	"Sound",
	"SoundGroup",
	"Sparkles",
	"SpawnLocation",
	"SpecialMesh",
	"SphereHandleAdornment",
	"SpotLight",
	"SpringConstraint",
	"StringValue",
	"SunRaysEffect",
	"SurfaceAppearance",
	"SurfaceGui",
	"SurfaceLight",
	"SurfaceSelection",
	"Team",
	"TextBox",
	"TextButton",
	"TextChannel",
	"TextChatCommand",
	"TextLabel",
	"Texture",
	"Tool",
	"Torque",
	"TorsionSpringConstraint",
	"Trail",
	"TremoloSoundEffect",
	"TrussPart",
	"UIAspectRatioConstraint",
	"UICorner",
	"UIDragDetector",
	"UIFlexItem",
	"UIGradient",
	"UIGridLayout",
	"UIListLayout",
	"UIPadding",
	"UIPageLayout",
	"UIScale",
	"UISizeConstraint",
	"UIStroke",
	"UITableLayout",
	"UITextSizeConstraint",
	"UniversalConstraint",
	"UnreliableRemoteEvent",
	"Vector3Value",
	"VectorForce",
	"VehicleSeat",
	"VideoFrame",
	"ViewportFrame",
	"WedgePart",
	"Weld",
	"WeldConstraint",
	"WireframeHandleAdornment",
	"WorldModel",
	"WrapLayer",
	"WrapTarget",
}

print("@@BEGIN emu_names")

for _, class in ipairs(classes) do
	local ok, inst = pcall(Instance.new, class)

	if ok then
		emit("name", class, inst.Name)
	end
end

local services = {
	"Workspace",
	"Players",
	"Lighting",
	"ReplicatedStorage",
	"ReplicatedFirst",
	"StarterGui",
	"StarterPack",
	"StarterPlayer",
	"SoundService",
	"TweenService",
	"RunService",
	"UserInputService",
	"ContextActionService",
	"HttpService",
	"Debris",
	"CollectionService",
	"PhysicsService",
	"TextService",
	"Teams",
	"MarketplaceService",
	"TeleportService",
	"GuiService",
	"ContentProvider",
	"PathfindingService",
	"TextChatService",
	"Chat",
	"LocalizationService",
	"PolicyService",
	"GroupService",
	"BadgeService",
	"SocialService",
	"VRService",
	"HapticService",
	"Stats",
	"LogService",
	"AssetService",
	"InsertService",
	"ProximityPromptService",
	"MaterialService",
	"AvatarEditorService",
	"NetworkClient",
	"ScriptContext",
	"ServerStorage",
	"ServerScriptService",
	"AnalyticsService",
	"AnimationClipProvider",
	"KeyframeSequenceProvider",
	"TestService",
	"VoiceChatService",
	"VirtualInputManager",
	"VirtualUser",
	"Geometry",
	"GamepadService",
	"ControllerService",
	"NotificationService",
	"MessagingService",
	"DataStoreService",
	"MemoryStoreService",
	"ExperienceService",
	"CaptureService",
	"GeometryService",
	"EncodingService",
	"SerializationService",
}

for _, name in ipairs(services) do
	local ok, s = pcall(game.GetService, game, name)

	if ok and s then
		emit("service", name, s.Name, s.ClassName)
	else
		emit("noservice", name, (tostring(s):gsub("%s+", " ")))
	end
end

print("@@END emu_names")
return n