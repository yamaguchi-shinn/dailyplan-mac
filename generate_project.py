from pathlib import Path
import plistlib

p=Path(__file__).parent
objects={}
def oid(name):
    import hashlib
    return hashlib.sha1(name.encode()).hexdigest()[:24].upper()
def add(key,isa,**kw):
    objects[oid(key)]={'isa':isa,**kw};return oid(key)
def ref(name):return oid(name)

files={}
SHARED=[('models','Shared/PlanModels.swift'),('repo','Shared/PlanRepository.swift'),('import','Shared/PlanImport.swift'),('focus','Shared/FocusLog.swift'),('quickadd','Shared/QuickAdd.swift')]
APPSRC=[('app','App/DailyPlanApp.swift'),('store','App/PlanStore.swift'),('today','App/TodayViews.swift'),('planviews','App/PlanViews.swift'),('editors','App/Editors.swift'),('transfer','App/TransferView.swift'),('focusviews','App/FocusViews.swift'),('routines','App/RoutineSetupView.swift'),('hotkey','App/GlobalHotKey.swift'),('menubar','App/MenuBarViews.swift'),('theme','App/Theme.swift')]
for name,path in SHARED+APPSRC+[('widget','Widget/DailyPlanWidget.swift')]:
    files[name]=add(name,'PBXFileReference',lastKnownFileType='sourcecode.swift',path=path,sourceTree='<group>')
files['icon']=add('icon','PBXFileReference',lastKnownFileType='image.icns',path='App/Resources/AppIcon.icns',sourceTree='<group>')
add('appProduct','PBXFileReference',explicitFileType='wrapper.application',path='DailyPlan.app',sourceTree='BUILT_PRODUCTS_DIR',includeInIndex=0)
add('widgetProduct','PBXFileReference',explicitFileType='wrapper.app-extension',path='DailyPlanWidget.appex',sourceTree='BUILT_PRODUCTS_DIR',includeInIndex=0)
add('products','PBXGroup',children=[ref('appProduct'),ref('widgetProduct')],name='Products',sourceTree='<group>')
add('root','PBXGroup',children=list(files.values())+[ref('products')],sourceTree='<group>')
for target,srcs in [('host',[n for n,_ in SHARED+APPSRC]),('extension',[n for n,_ in SHARED]+['widget'])]:
    builds=[]
    for src in srcs:builds.append(add(target+src,'PBXBuildFile',fileRef=files[src]))
    add(target+'Sources','PBXSourcesBuildPhase',buildActionMask=2147483647,files=builds,runOnlyForDeploymentPostprocessing=0)
    add(target+'Frameworks','PBXFrameworksBuildPhase',buildActionMask=2147483647,files=[],runOnlyForDeploymentPostprocessing=0)
add('hostIconBuild','PBXBuildFile',fileRef=files['icon'])
add('hostResources','PBXResourcesBuildPhase',buildActionMask=2147483647,files=[ref('hostIconBuild')],runOnlyForDeploymentPostprocessing=0)
add('embedBuild','PBXBuildFile',fileRef=ref('widgetProduct'),settings={'ATTRIBUTES':['RemoveHeadersOnCopy']})
add('embed','PBXCopyFilesBuildPhase',buildActionMask=2147483647,dstPath='',dstSubfolderSpec=13,files=[ref('embedBuild')],name='Embed App Extensions',runOnlyForDeploymentPostprocessing=0)
add('proxy','PBXContainerItemProxy',containerPortal=ref('project'),proxyType=1,remoteGlobalIDString=ref('extension'),remoteInfo='DailyPlanWidget')
add('dependency','PBXTargetDependency',target=ref('extension'),targetProxy=ref('proxy'))

for target,product,bundle,info,ent in [('host','appProduct','local.dailyplan','App/Info.plist','App/App.entitlements'),('extension','widgetProduct','local.dailyplan.widget','Widget/Info.plist','Widget/Widget.entitlements')]:
    configs=[]
    for mode in ['Debug','Release']:
        settings={'PRODUCT_BUNDLE_IDENTIFIER':bundle,'PRODUCT_NAME':'DailyPlan' if target=='host' else 'DailyPlanWidget','INFOPLIST_FILE':info,'CODE_SIGN_ENTITLEMENTS':ent,'CODE_SIGN_STYLE':'Automatic','SWIFT_VERSION':'5.0','MACOSX_DEPLOYMENT_TARGET':'14.0','ENABLE_APP_SANDBOX':'YES','GENERATE_INFOPLIST_FILE':'NO','LD_RUNPATH_SEARCH_PATHS':['$(inherited)','@executable_path/../Frameworks'],'SDKROOT':'macosx','SWIFT_OPTIMIZATION_LEVEL':'-Onone' if mode=='Debug' else '-O'}
        if target=='extension':settings.update({'APPLICATION_EXTENSION_API_ONLY':'YES','SKIP_INSTALL':'YES'})
        configs.append(add(target+mode,'XCBuildConfiguration',buildSettings=settings,name=mode))
    add(target+'Configs','XCConfigurationList',buildConfigurations=configs,defaultConfigurationIsVisible=0,defaultConfigurationName='Release')
    add(target,'PBXNativeTarget',buildConfigurationList=ref(target+'Configs'),buildPhases=[ref(target+'Sources'),ref(target+'Frameworks')]+([ref('hostResources'),ref('embed')] if target=='host' else []),buildRules=[],dependencies=[ref('dependency')] if target=='host' else [],name='DailyPlan' if target=='host' else 'DailyPlanWidget',productName='DailyPlan' if target=='host' else 'DailyPlanWidget',productReference=ref(product),productType='com.apple.product-type.application' if target=='host' else 'com.apple.product-type.app-extension')
pc=[]
for mode in ['Debug','Release']:
    pc.append(add('project'+mode,'XCBuildConfiguration',name=mode,buildSettings={'CLANG_ENABLE_MODULES':'YES','SWIFT_VERSION':'5.0','MACOSX_DEPLOYMENT_TARGET':'14.0','SDKROOT':'macosx','SWIFT_EMIT_LOC_STRINGS':'YES'}))
add('projectConfigs','XCConfigurationList',buildConfigurations=pc,defaultConfigurationIsVisible=0,defaultConfigurationName='Release')
add('project','PBXProject',attributes={'LastUpgradeCheck':'1600','TargetAttributes':{ref('host'):{'CreatedOnToolsVersion':'16.0','SystemCapabilities':{'com.apple.ApplicationGroups.iOS':{'enabled':1}}},ref('extension'):{'CreatedOnToolsVersion':'16.0','SystemCapabilities':{'com.apple.ApplicationGroups.iOS':{'enabled':1}}}}},buildConfigurationList=ref('projectConfigs'),compatibilityVersion='Xcode 14.0',developmentRegion='zh-Hans',hasScannedForEncodings=0,knownRegions=['en','zh-Hans','Base'],mainGroup=ref('root'),productRefGroup=ref('products'),projectDirPath='',projectRoot='',targets=[ref('host'),ref('extension')])

def dump(v,level=0):
    if isinstance(v,dict):return '{\n'+''.join('\t'*(level+1)+dump(str(k))+' = '+dump(val,level+1)+';\n' for k,val in v.items())+'\t'*level+'}'
    if isinstance(v,list):return '( '+', '.join(dump(x,level) for x in v)+' )'
    if isinstance(v,int):return str(v)
    return '"'+str(v).replace('\\','\\\\').replace('"','\\"')+'"'
root={'archiveVersion':1,'classes':{},'objectVersion':56,'objects':objects,'rootObject':ref('project')}
(p/'DailyPlan.xcodeproj/project.pbxproj').write_text('// !$*UTF8*$!\n'+dump(root)+'\n')

base={'CFBundleDevelopmentRegion':'zh-Hans','CFBundleExecutable':'$(EXECUTABLE_NAME)','CFBundleIdentifier':'$(PRODUCT_BUNDLE_IDENTIFIER)','CFBundleInfoDictionaryVersion':'6.0','CFBundleName':'$(PRODUCT_NAME)','CFBundleShortVersionString':'1.0','CFBundleVersion':'1','LSMinimumSystemVersion':'$(MACOSX_DEPLOYMENT_TARGET)'}
app={**base,'CFBundleDisplayName':'今日任务','CFBundlePackageType':'APPL','NSPrincipalClass':'NSApplication','CFBundleURLTypes':[{'CFBundleURLName':'DailyPlan','CFBundleURLSchemes':['dailyplan']}],'NSHighResolutionCapable':True,'CFBundleIconFile':'AppIcon'}
widget={**base,'CFBundleDisplayName':'今日任务','CFBundlePackageType':'XPC!','NSExtension':{'NSExtensionPointIdentifier':'com.apple.widgetkit-extension'}}
ent={'com.apple.security.app-sandbox':True,'com.apple.security.temporary-exception.files.home-relative-path.read-write':['/Library/Application Support/DailyPlan/']}
appent={**ent,'com.apple.security.files.user-selected.read-write':True}
for path,value in [('App/Info.plist',app),('Widget/Info.plist',widget),('App/App.entitlements',appent),('Widget/Widget.entitlements',ent)]:
    with (p/path).open('wb') as f:plistlib.dump(value,f)
scheme=f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.3">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{ref('host')}" BuildableName="DailyPlan.app" BlueprintName="DailyPlan" ReferencedContainer="container:DailyPlan.xcodeproj"/></BuildActionEntry></BuildActionEntries></BuildAction>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{ref('host')}" BuildableName="DailyPlan.app" BlueprintName="DailyPlan" ReferencedContainer="container:DailyPlan.xcodeproj"/></BuildableProductRunnable></LaunchAction>
<ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"/>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/></Scheme>'''
(p/'DailyPlan.xcodeproj/xcshareddata/xcschemes/DailyPlan.xcscheme').write_text(scheme)
