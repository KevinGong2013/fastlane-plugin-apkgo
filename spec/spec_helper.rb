$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))

# ostruct is no longer auto-loaded on Ruby >= 3.4 and isn't guaranteed on 2.7;
# fastlane's bundled actions (e.g. s3.rb) reference OpenStruct unqualified, so
# require it before Fastlane.load_actions to avoid `uninitialized constant
# Fastlane::OpenStruct`.
require "ostruct"
require "webmock/rspec"
require "fastlane"
require "fastlane/plugin/apkgo"

# Load default actions so SharedValues constants (e.g. GRADLE_APK_OUTPUT_PATH,
# referenced by the :apk default) are defined.
Fastlane.load_actions

WebMock.disable_net_connect!

RSpec.configure do |config|
  config.expect_with(:rspec) { |c| c.syntax = :expect }
end
