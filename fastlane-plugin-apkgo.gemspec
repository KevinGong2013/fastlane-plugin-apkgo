lib = File.expand_path("lib", __dir__)
$LOAD_PATH.unshift(lib) unless $LOAD_PATH.include?(lib)
require "fastlane/plugin/apkgo/version"

Gem::Specification.new do |spec|
  spec.name          = "fastlane-plugin-apkgo"
  spec.version       = Fastlane::Apkgo::VERSION
  spec.author        = "KevinGong2013"
  spec.email         = "aoxianglele2010@gmail.com"

  spec.summary       = "Publish an APK to Chinese app stores via the apkgo cloud Open API"
  spec.homepage      = "https://github.com/KevinGong2013/fastlane-plugin-apkgo"
  spec.license       = "MIT"

  spec.files         = Dir["lib/**/*"] + %w[README.md LICENSE]
  spec.require_paths = ["lib"]
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.required_ruby_version = ">= 2.6"

  # No runtime deps beyond Ruby stdlib (net/http, json, digest) and fastlane.

  spec.add_development_dependency("bundler")
  spec.add_development_dependency("fastlane", ">= 2.200.0")
  spec.add_development_dependency("rake")
  spec.add_development_dependency("rspec")
  spec.add_development_dependency("rubocop", "1.50.2")
  spec.add_development_dependency("webmock")
end
