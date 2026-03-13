Pod::Spec.new do |s|
  s.name             = 'wifi_aware_p2p'
  s.version          = '0.1.0'
  s.summary          = 'Flutter plugin for Wi-Fi Aware (NAN) peer-to-peer discovery and communication.'
  s.description      = <<-DESC
Flutter plugin for Wi-Fi Aware peer-to-peer discovery and communication.
Enables direct device-to-device messaging and data transfer without internet,
access points, or servers. Requires iOS 26+ and Xcode with iOS 26 SDK.
                       DESC
  s.homepage         = 'https://github.com/nblaurenciana/wifi_aware_p2p'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'nblaurenciana' => 'nblaurenciana@users.noreply.github.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.platform         = :ios, '26.0'
  s.swift_version    = '5.0'
  s.dependency 'Flutter'
  s.frameworks       = 'Network', 'WiFiAware', 'DeviceDiscoveryUI'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386',
  }
end
