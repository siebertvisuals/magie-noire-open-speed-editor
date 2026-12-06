return {
  LrSdkVersion = 10.0,
  LrSdkMinimumVersion = 6.0,
  LrToolkitIdentifier = 'com.speedtoolbox.lightroom',
  LrPluginName = 'Speed Toolbox',
  LrInitPlugin = 'Init.lua',
  LrShutdownPlugin = 'Shutdown.lua',
  LrForceInitPlugin = true,
  -- Fichier › Modules externes supplémentaires
  LrExportMenuItems = {
    { title = 'Speed Toolbox : état', file = 'Status.lua' },
  },
  -- Bibliothèque › Modules externes supplémentaires
  LrLibraryMenuItems = {
    { title = 'Speed Toolbox : état', file = 'Status.lua' },
  },
  VERSION = { major = 0, minor = 2, revision = 3 },
}
