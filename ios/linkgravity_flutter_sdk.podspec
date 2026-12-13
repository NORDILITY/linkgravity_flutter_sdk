#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint linkgravity_flutter_sdk.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'linkgravity_flutter_sdk'
  s.version          = '0.6.1'
  s.summary          = 'LinkGravity Flutter SDK for deferred deep linking, link generation, and attribution.'
  s.description      = <<-DESC
LinkGravity Flutter SDK for Universal Links, App Links, deferred deep linking,
short link creation, and event/conversion attribution.
                       DESC
  s.homepage         = 'https://github.com/nordility/linkgravity_flutter_sdk'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Nordility' => 'hello@linkgravity.io' }
  s.source           = { :path => '.' }
  s.source_files = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform = :ios, '12.0'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'

  # Privacy manifest: the data the SDK collects by default (see "iOS privacy" in the README).
  s.resource_bundles = {'linkgravity_flutter_sdk_privacy' => ['Resources/PrivacyInfo.xcprivacy']}
end
