$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))

require "webmock/rspec"
require "fastlane"
require "fastlane/plugin/apkgo"

# fastlane spec boilerplate: route UI through the test logger.
Fastlane.load_actions

WebMock.disable_net_connect!

RSpec.configure do |config|
  config.expect_with(:rspec) { |c| c.syntax = :expect }
end
