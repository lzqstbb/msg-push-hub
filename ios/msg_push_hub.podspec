Pod::Spec.new do |s|
  s.name = 'msg_push_hub'
  s.version = '0.1.0'
  s.summary = 'FlashInfo notification registration'
  s.homepage = 'https://flashinfo.top'
  s.author = 'FlashInfo'
  s.license = { :type => 'MIT', :file => '../LICENSE' }
  s.source = { :path => '.' }
  s.source_files = 'Classes/**/*.swift'
  s.dependency 'Flutter'
  s.platform = :ios, '13.0'
  s.swift_version = '5.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
