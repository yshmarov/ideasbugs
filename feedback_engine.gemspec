# frozen_string_literal: true

Gem::Specification.new do |spec|
  spec.name = 'feedback_engine'
  spec.version = '0.4.3'
  spec.authors = ['Yaroslav Shmarov']
  spec.email = ['yaroslav.shmarov@clickfunnels.com']

  spec.summary = 'Renamed to ideasbugs — install that gem instead.'
  spec.description = 'feedback_engine has been renamed to ideasbugs. This release is a deprecation pointer that loads ideasbugs.'
  spec.homepage = 'https://github.com/yshmarov/ideasbugs'
  spec.license = 'MIT'
  spec.required_ruby_version = '>= 3.2'

  spec.metadata['homepage_uri'] = spec.homepage
  spec.metadata['source_code_uri'] = spec.homepage
  spec.metadata['changelog_uri'] = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata['bug_tracker_uri'] = "#{spec.homepage}/issues"
  spec.metadata['rubygems_mfa_required'] = 'true'

  spec.files = ['lib/feedback_engine.rb', 'README.md', 'MIT-LICENSE']
  spec.require_paths = ['lib']

  spec.add_dependency 'ideasbugs', '>= 0.5'

  spec.post_install_message = <<~MSG
    feedback_engine has been renamed to ideasbugs.
    Update your Gemfile:  gem "ideasbugs"
    Upgrade notes:        https://github.com/yshmarov/ideasbugs/blob/main/CHANGELOG.md#050-2026-07-25
  MSG
end
