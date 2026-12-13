return {
  LrSdkVersion = 10.0,
  LrSdkMinimumVersion = 6.0,
  LrToolkitIdentifier = 'com.speedtoolbox.lightroom',
  LrPluginName = 'Speed Toolbox',
  LrInitPlugin = 'Init.lua',
  LrShutdownPlugin = 'Shutdown.lua',
  LrForceInitPlugin = true,
  -- File › Plug-in Extras
  LrExportMenuItems = {
    { title = 'Speed Toolbox: status', file = 'Status.lua' },
  },
  -- Library › Plug-in Extras
  LrLibraryMenuItems = {
    { title = 'Speed Toolbox: status', file = 'Status.lua' },
  },
  VERSION = { major = 0, minor = 2, revision = 9 },
}
