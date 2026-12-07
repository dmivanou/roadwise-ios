#!/usr/bin/env ruby
require 'xcodeproj'
root = File.expand_path(__dir__)
project = Xcodeproj::Project.new(File.join(root, 'Roadwise.xcodeproj'))
project.root_object.development_region = 'ru'
project.root_object.known_regions = %w[ru de pl en kk uz be]
target = project.new_target(:application, 'Roadwise', :ios, '17.0')
%w[Sources Core].each do |folder|
  group = project.main_group.new_group(folder, folder)
  Dir.glob(File.join(root, folder, '*.swift')).sort.each { |file| target.source_build_phase.add_file_reference(group.new_file(File.basename(file))) }
end
resources = project.main_group.new_group('Resources', 'Resources')
Dir.glob(File.join(root, 'Resources', '*')).sort.each do |file|
  next unless %w[.json .png .md .mp4 .usdz].include?(File.extname(file))
  target.resources_build_phase.add_file_reference(resources.new_file(File.basename(file)))
end
localized = resources.new_variant_group('InfoPlist.strings')
%w[ru de pl en kk uz be].each do |language|
  file = localized.new_file(language + '.lproj/InfoPlist.strings')
  file.name = language
end
target.resources_build_phase.add_file_reference(localized)
target.resources_build_phase.add_file_reference(project.main_group.new_file('Assets.xcassets'))
project.main_group.new_file('Info.plist')
target.build_configurations.each do |config|
  config.build_settings.merge!({
    'PRODUCT_BUNDLE_IDENTIFIER' => 'com.anonymous.roadwise-app',
    'PRODUCT_NAME' => 'Roadwise', 'SWIFT_VERSION' => '5.0',
    'INFOPLIST_FILE' => 'Info.plist', 'GENERATE_INFOPLIST_FILE' => 'NO',
    'CURRENT_PROJECT_VERSION' => '38', 'MARKETING_VERSION' => '0.2.0',
    'TARGETED_DEVICE_FAMILY' => '1', 'DEVELOPMENT_TEAM' => 'X5L3RQ5ZUS',
    'CODE_SIGN_STYLE' => 'Automatic', 'ASSETCATALOG_COMPILER_APPICON_NAME' => 'AppIcon',
    'SWIFT_EMIT_LOC_STRINGS' => 'YES', 'ENABLE_USER_SCRIPT_SANDBOXING' => 'YES'
  })
end
project.save
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(target)
scheme.set_launch_target(target)
scheme.save_as(File.join(root, 'Roadwise.xcodeproj'), 'Roadwise', true)
