#!/usr/bin/env python3
import os, uuid
from pathlib import Path

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROJ = os.path.join(ROOT, "NotificationIsland.xcodeproj")
_ver = (Path(ROOT) / "VERSION").read_text().strip().split("\n")
MARKETING_VERSION = _ver[0].strip()
BUILD_NUMBER = _ver[1].strip() if len(_ver) > 1 else "1"

def uid():
    return uuid.uuid4().hex[:24].upper()

app_sources = ["App.swift","AppAdapter.swift","AppLauncher.swift","AIAdapter.swift",
               "AISettingsStore.swift","AISessionStore.swift","AISessionsView.swift","PreferencesStore.swift","HookServer.swift","TerminalJump.swift","NotificationDBWatcher.swift","ApprovalNotifier.swift","GlobalHotKey.swift","Diagnostics.swift","ChangelogView.swift","UpdateChecker.swift","Config.swift","DingTalkAdapter.swift","Log.swift",
               "MenuBarBadgeReader.swift","Models.swift","NotchBarView.swift","NotchPanel.swift","VibePanelView.swift",
               "NotificationStore.swift","NotificationReader.swift","NotificationOpener.swift","AppInfo.swift","SettingsView.swift","WeChatAdapter.swift",
               "WidgetSnapshot.swift","DshPluginInstaller.swift","UsageStore.swift"]
widget_sources = ["NotificationIslandWidget.swift"]

ids = {}
for key in ["project","mainGroup","productsGroup","appGroup","widgetGroup",
            "appTarget","widgetTarget","appProduct","widgetProduct",
            "infoAppRef","infoWidgetRef","appEntitlementsRef","widgetEntitlementsRef",
            "iconRef","iconBuild","changelogRef","changelogBuild","hookScriptRef","hookScriptBuild","installScriptRef","installScriptBuild",
            "pluginJsRef","pluginJsBuild","pluginPkgRef","pluginPkgBuild",
            "appSourcesPhase","appFrameworksPhase","appResourcesPhase","appEmbedPhase",
            "widgetSourcesPhase","widgetFrameworksPhase","widgetResourcesPhase",
            "projDebug","projRelease","appDebug","appRelease","widgetDebug","widgetRelease",
            "projConfigList","appConfigList","widgetConfigList"]:
    ids[key] = uid()

# Vibe Island 风格的 agent 图标，作为资源打包进 app。
agent_icons = ["dsh-agent-icon", "claude-agent-icon", "codex-agent-icon",
               "deepseek-agent-icon", "workbuddy-agent-icon", "qoder-agent-icon", "codebuddy-agent-icon"]
for icon in agent_icons:
    ids["iconref_" + icon] = uid()
    ids["iconbuild_" + icon] = uid()

# 预生成图标行片段，供 f-string 直接插入（避免切断 f-string）。
icon_group_lines = "\n".join(f"\t\t\t\t{ids['iconref_' + icon]} /* {icon}.png */," for icon in agent_icons)
icon_resource_lines = "\n".join(f"\t\t\t\t{ids['iconbuild_' + icon]} /* {icon}.png in Resources */," for icon in agent_icons)

app_ref = {name: uid() for name in app_sources}
widget_ref = {name: uid() for name in widget_sources}
app_build = {name: uid() for name in app_sources}
widget_build = {name: uid() for name in widget_sources}
embed_build = uid()

out = []
A = out.append
A("// !$*UTF8*$!")
A("{")
A("\tarchiveVersion = 1;")
A("\tclasses = {")
A("\t};")
A("\tobjectVersion = 56;")
A("\tobjects = {")

A(f'''
/* Begin PBXProject section */
		{ids['project']} /* Project object */ = {{
			isa = PBXProject;
			attributes = {{
				BuildIndependentTargetsInParallel = 1;
				LastUpgradeCheck = 2700;
				TargetAttributes = {{
					{ids['appTarget']} = {{ CreatedOnToolsVersion = 27.2; }};
					{ids['widgetTarget']} = {{
						CreatedOnToolsVersion = 27.2;
						EmbedInApplication = {ids['appProduct']} /* NotificationIsland.app */;
					}};
				}};
			}};
			buildConfigurationList = {ids['projConfigList']} /* Build configuration list for PBXProject */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = en;
			hasScannedForEncodings = 0;
			knownRegions = ( en, Base );
			mainGroup = {ids['mainGroup']};
			productRefGroup = {ids['productsGroup']} /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				{ids['appTarget']} /* NotificationIsland */,
				{ids['widgetTarget']} /* NotificationIslandWidget */,
			);
		}};
/* End PBXProject section */''')

A(f'''
/* Begin PBXNativeTarget section */
		{ids['appTarget']} /* NotificationIsland */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {ids['appConfigList']} /* Build configuration list for PBXNativeTarget "NotificationIsland" */;
			buildPhases = (
				{ids['appSourcesPhase']} /* Sources */,
				{ids['appFrameworksPhase']} /* Frameworks */,
				{ids['appResourcesPhase']} /* Resources */,
				{ids['appEmbedPhase']} /* Embed App Extensions */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = NotificationIsland;
			productName = NotificationIsland;
			productReference = {ids['appProduct']} /* NotificationIsland.app */;
			productType = "com.apple.product-type.application";
		}};
		{ids['widgetTarget']} /* NotificationIslandWidget */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {ids['widgetConfigList']} /* Build configuration list for PBXNativeTarget "NotificationIslandWidget" */;
			buildPhases = (
				{ids['widgetSourcesPhase']} /* Sources */,
				{ids['widgetFrameworksPhase']} /* Frameworks */,
				{ids['widgetResourcesPhase']} /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = NotificationIslandWidget;
			productName = NotificationIslandWidget;
			productReference = {ids['widgetProduct']} /* NotificationIslandWidget.appex */;
			productType = "com.apple.product-type.app-extension";
		}};
/* End PBXNativeTarget section */''')

A("\n/* Begin PBXFileReference section */")
A(f"\t\t{ids['appProduct']} /* NotificationIsland.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = NotificationIsland.app; sourceTree = BUILT_PRODUCTS_DIR; }};")
A(f"\t\t{ids['widgetProduct']} /* NotificationIslandWidget.appex */ = {{isa = PBXFileReference; explicitFileType = wrapper.app-extension; includeInIndex = 0; path = NotificationIslandWidget.appex; sourceTree = BUILT_PRODUCTS_DIR; }};")
A(f"\t\t{ids['infoAppRef']} /* Info-App.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = \"Info-App.plist\"; sourceTree = SOURCE_ROOT; }};")
A(f"\t\t{ids['infoWidgetRef']} /* Info-Widget.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = \"Info-Widget.plist\"; sourceTree = SOURCE_ROOT; }};")
A(f"\t\t{ids['appEntitlementsRef']} /* app.entitlements */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = \"scripts/app.entitlements\"; sourceTree = SOURCE_ROOT; }};")
A(f"\t\t{ids['widgetEntitlementsRef']} /* widget.entitlements */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = \"scripts/widget.entitlements\"; sourceTree = SOURCE_ROOT; }};")
A(f"\t\t{ids['iconRef']} /* Notch.icns */ = {{isa = PBXFileReference; lastKnownFileType = image.icns; path = Notch.icns; sourceTree = \"<group>\"; }};")
for icon in agent_icons:
    A(f"\t\t{ids['iconref_' + icon]} /* {icon}.png */ = {{isa = PBXFileReference; lastKnownFileType = image.png; path = \"AgentIcons/{icon}.png\"; sourceTree = SOURCE_ROOT; }};")
A(f"\t\t{ids['changelogRef']} /* CHANGELOG.md */ = {{isa = PBXFileReference; lastKnownFileType = text; path = CHANGELOG.md; sourceTree = \"<group>\"; }};")
A(f"\t\t{ids['hookScriptRef']} /* notch-hook.py */ = {{isa = PBXFileReference; lastKnownFileType = text.script.python; path = \"scripts/notch-hook.py\"; sourceTree = SOURCE_ROOT; }};")
A(f"\t\t{ids['installScriptRef']} /* notch-hook-install.py */ = {{isa = PBXFileReference; lastKnownFileType = text.script.python; path = \"scripts/notch-hook-install.py\"; sourceTree = SOURCE_ROOT; }};")
A(f"\t\t{ids['pluginJsRef']} /* index.js */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.javascript; path = \"plugin-notch-bridge/index.js\"; sourceTree = SOURCE_ROOT; }};")
A(f"\t\t{ids['pluginPkgRef']} /* package.json */ = {{isa = PBXFileReference; lastKnownFileType = text.json; path = \"plugin-notch-bridge/package.json\"; sourceTree = SOURCE_ROOT; }};")
for name in app_sources:
    A(f"\t\t{app_ref[name]} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {name}; sourceTree = \"<group>\"; }};")
for name in widget_sources:
    A(f"\t\t{widget_ref[name]} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {name}; sourceTree = \"<group>\"; }};")
A("/* End PBXFileReference section */")

A(f'''
/* Begin PBXFrameworksBuildPhase section */
		{ids['appFrameworksPhase']} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{ids['widgetFrameworksPhase']} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXFrameworksBuildPhase section */''')

A(f'''
/* Begin PBXGroup section */
		{ids['mainGroup']} = {{
			isa = PBXGroup;
			children = (
				{ids['appGroup']} /* NotificationIsland */,
				{ids['widgetGroup']} /* NotificationIslandWidget */,
				{ids['infoAppRef']} /* Info-App.plist */,
				{ids['infoWidgetRef']} /* Info-Widget.plist */,
				{ids['appEntitlementsRef']} /* app.entitlements */,
				{ids['widgetEntitlementsRef']} /* widget.entitlements */,
				{ids['iconRef']} /* Notch.icns */,
				{ids['changelogRef']} /* CHANGELOG.md */,
				{icon_group_lines}
				{ids['hookScriptRef']} /* notch-hook.py */,
				{ids['installScriptRef']} /* notch-hook-install.py */,
				{ids['pluginJsRef']} /* index.js */,
				{ids['pluginPkgRef']} /* package.json */,
				{ids['productsGroup']} /* Products */,
			);
			sourceTree = "<group>";
		}};
		{ids['productsGroup']} /* Products */ = {{
			isa = PBXGroup;
			children = (
				{ids['appProduct']} /* NotificationIsland.app */,
				{ids['widgetProduct']} /* NotificationIslandWidget.appex */,
			);
			name = Products;
			sourceTree = "<group>";
		}};
		{ids['appGroup']} /* NotificationIsland */ = {{
			isa = PBXGroup;
			children = (''')
for name in app_sources:
    A(f"\t\t\t\t{app_ref[name]} /* {name} */,")
A(f'''
			);
			path = Sources/NotificationIsland;
			sourceTree = SOURCE_ROOT;
		}};
		{ids['widgetGroup']} /* NotificationIslandWidget */ = {{
			isa = PBXGroup;
			children = (''')
for name in widget_sources:
    A(f"\t\t\t\t{widget_ref[name]} /* {name} */,")
A(f'''
			);
			path = Sources/NotificationIslandWidget;
			sourceTree = SOURCE_ROOT;
		}};
/* End PBXGroup section */''')

A("\n/* Begin PBXBuildFile section */")
for name in app_sources:
    A(f"\t\t{app_build[name]} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {app_ref[name]} /* {name} */; }};")
for name in widget_sources:
    A(f"\t\t{widget_build[name]} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {widget_ref[name]} /* {name} */; }};")
A(f"\t\t{embed_build} /* NotificationIslandWidget.appex in Embed App Extensions */ = {{isa = PBXBuildFile; fileRef = {ids['widgetProduct']} /* NotificationIslandWidget.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};")
A(f"\t\t{ids['iconBuild']} /* Notch.icns in Resources */ = {{isa = PBXBuildFile; fileRef = {ids['iconRef']} /* Notch.icns */; }};")
for icon in agent_icons:
    A(f"\t\t{ids['iconbuild_' + icon]} /* {icon}.png in Resources */ = {{isa = PBXBuildFile; fileRef = {ids['iconref_' + icon]} /* {icon}.png */; }};")
A(f"\t\t{ids['changelogBuild']} /* CHANGELOG.md in Resources */ = {{isa = PBXBuildFile; fileRef = {ids['changelogRef']} /* CHANGELOG.md */; }};")
A(f"\t\t{ids['hookScriptBuild']} /* notch-hook.py in Resources */ = {{isa = PBXBuildFile; fileRef = {ids['hookScriptRef']} /* notch-hook.py */; }};")
A(f"\t\t{ids['installScriptBuild']} /* notch-hook-install.py in Resources */ = {{isa = PBXBuildFile; fileRef = {ids['installScriptRef']} /* notch-hook-install.py */; }};")
A(f"\t\t{ids['pluginJsBuild']} /* index.js in Resources */ = {{isa = PBXBuildFile; fileRef = {ids['pluginJsRef']} /* index.js */; }};")
A(f"\t\t{ids['pluginPkgBuild']} /* package.json in Resources */ = {{isa = PBXBuildFile; fileRef = {ids['pluginPkgRef']} /* package.json */; }};")
A("/* End PBXBuildFile section */")

A(f'''
/* Begin PBXCopyFilesBuildPhase section */
		{ids['appEmbedPhase']} /* Embed App Extensions */ = {{
			isa = PBXCopyFilesBuildPhase;
			buildActionMask = 2147483647;
			dstPath = "$(CONTENTS_FOLDER_PATH)/PlugIns";
			dstSubfolderSpec = 16;
			files = (
				{embed_build} /* NotificationIslandWidget.appex in Embed App Extensions */,
			);
			name = "Embed App Extensions";
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXCopyFilesBuildPhase section */''')

A(f'''
/* Begin PBXResourcesBuildPhase section */
		{ids['appResourcesPhase']} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{ids['iconBuild']} /* Notch.icns in Resources */,
				{icon_resource_lines}
				{ids['changelogBuild']} /* CHANGELOG.md in Resources */,
				{ids['hookScriptBuild']} /* notch-hook.py in Resources */,
				{ids['installScriptBuild']} /* notch-hook-install.py in Resources */,
				{ids['pluginJsBuild']} /* index.js in Resources */,
				{ids['pluginPkgBuild']} /* package.json in Resources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{ids['widgetResourcesPhase']} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXResourcesBuildPhase section */''')

A(f'''
/* Begin PBXSourcesBuildPhase section */
		{ids['appSourcesPhase']} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (''')
for name in app_sources:
    A(f"\t\t\t\t{app_build[name]} /* {name} in Sources */,")
A(f'''
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{ids['widgetSourcesPhase']} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (''')
for name in widget_sources:
    A(f"\t\t\t\t{widget_build[name]} /* {name} in Sources */,")
A(f'''
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXSourcesBuildPhase section */''')

proj_common = '''			buildSettings = {
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_OBJC_ARC = YES;
				CLANG_ENABLE_MODULES = YES;
				COPY_PHASE_STRIP = NO;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				GCC_C_LANGUAGE_STANDARD = gnu17;
				GCC_NO_COMMON_BLOCKS = YES;
				GCC_WARN_64_TO_32_BIT_CONVERSION = YES;
				GCC_WARN_ABOUT_RETURN_TYPE = YES_ERROR;
				GCC_WARN_UNDECLARED_SELECTOR = YES;
				GCC_WARN_UNINITIALIZED_AUTOS = YES_AGGRESSIVE;
				GCC_WARN_UNUSED_FUNCTION = YES;
				GCC_WARN_UNUSED_VARIABLE = YES;
				MACOSX_DEPLOYMENT_TARGET = 14.0;
				SDKROOT = macosx;
				SWIFT_VERSION = 5.0;
			};'''
A(f'''
/* Begin XCBuildConfiguration section */
		{ids['projDebug']} /* Debug */ = {{
			isa = XCBuildConfiguration;
{proj_common}
			name = Debug;
		}};
		{ids['projRelease']} /* Release */ = {{
			isa = XCBuildConfiguration;
{proj_common}
			name = Release;
		}};''')

app_common = f'''			buildSettings = {{
				CODE_SIGN_IDENTITY = "Notification Island Local Signing";
				CODE_SIGN_STYLE = Manual;
				COMBINE_HIDPI_IMAGES = YES;
				CURRENT_PROJECT_VERSION = {BUILD_NUMBER};
				ENABLE_HARDENED_RUNTIME = NO;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = Info-App.plist;
				LD_RUNPATH_SEARCH_PATHS = ( "$(inherited)", "@executable_path/../Frameworks", );
				MARKETING_VERSION = {MARKETING_VERSION};
				PRODUCT_BUNDLE_IDENTIFIER = com.local.notification-island;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = YES;
			}};'''
A(f'''
		{ids['appDebug']} /* Debug */ = {{
			isa = XCBuildConfiguration;
{app_common}
			name = Debug;
		}};
		{ids['appRelease']} /* Release */ = {{
			isa = XCBuildConfiguration;
{app_common}
			name = Release;
		}};''')

widget_common = f'''			buildSettings = {{
				CODE_SIGN_IDENTITY = "Notification Island Local Signing";
				CODE_SIGN_STYLE = Manual;
				COMBINE_HIDPI_IMAGES = YES;
				CURRENT_PROJECT_VERSION = {BUILD_NUMBER};
				ENABLE_HARDENED_RUNTIME = NO;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = Info-Widget.plist;
				LD_RUNPATH_SEARCH_PATHS = ( "$(inherited)", "@executable_path/../../Frameworks", "@executable_path/../../../", );
				MARKETING_VERSION = {MARKETING_VERSION};
				PRODUCT_BUNDLE_IDENTIFIER = com.local.notification-island.widget;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SKIP_INSTALL = YES;
				SWIFT_EMIT_LOC_STRINGS = YES;
			}};'''
A(f'''
		{ids['widgetDebug']} /* Debug */ = {{
			isa = XCBuildConfiguration;
{widget_common}
			name = Debug;
		}};
		{ids['widgetRelease']} /* Release */ = {{
			isa = XCBuildConfiguration;
{widget_common}
			name = Release;
		}};
/* End XCBuildConfiguration section */''')

A(f'''
/* Begin XCConfigurationList section */
		{ids['projConfigList']} /* Build configuration list for PBXProject */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{ids['projDebug']} /* Debug */,
				{ids['projRelease']} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{ids['appConfigList']} /* Build configuration list for PBXNativeTarget "NotificationIsland" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{ids['appDebug']} /* Debug */,
				{ids['appRelease']} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{ids['widgetConfigList']} /* Build configuration list for PBXNativeTarget "NotificationIslandWidget" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{ids['widgetDebug']} /* Debug */,
				{ids['widgetRelease']} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
/* End XCConfigurationList section */''')

A("\t};")
A(f"\trootObject = {ids['project']} /* Project object */;")
A("}")

os.makedirs(PROJ, exist_ok=True)
with open(os.path.join(PROJ, "project.pbxproj"), "w") as fh:
    fh.write("\n".join(out) + "\n")
print("Generated", os.path.join(PROJ, "project.pbxproj"))
