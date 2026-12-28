Gem::Specification.new do |s|
  s.name              = 'oxidized-script'
  s.version           = '0.7.0'
  s.licenses          = %w[Apache-2.0]
  s.platform          = Gem::Platform::RUBY
  s.authors           = ['Saku Ytti']
  s.email             = %w[saku@ytti.fi]
  s.homepage          = 'https://github.com/ytti/oxidized-script'
  s.summary           = 'cli + library for scripting network devices'
  s.description       = 'rancid clogin-like script to push configs to devices + library interface to do same'
  s.executables       = %w[oxs]
  # only what users need: not the specs, CI or development files
  s.files             = Dir['lib/**/*.rb'] + s.executables.map { |e| "bin/#{e}" } +
                        %w[CHANGELOG.md LICENSE README.md]
  s.require_path      = 'lib'

  s.metadata['source_code_uri']       = 'https://github.com/ytti/oxidized-script'
  s.metadata['changelog_uri']         = 'https://github.com/ytti/oxidized-script/blob/master/CHANGELOG.md'
  s.metadata['bug_tracker_uri']       = 'https://github.com/ytti/oxidized-script/issues'

  s.required_ruby_version = '>= 3.0'

  s.add_dependency 'oxidized',    '>= 1.0', '< 2'
  s.add_dependency 'slop',        '~> 4.6'

  # Development dependencies mostly follow oxidized's oxidized.gemspec.
  s.add_development_dependency 'minitest',         '>= 5.18', '<7'
  s.add_development_dependency 'mocha',            '>= 2.1', '< 5'
  s.add_development_dependency 'rake',             '~> 13.0'
  s.add_development_dependency 'rubocop',          '~> 1.93.0'
  s.add_development_dependency 'rubocop-minitest', '~> 0.41.0'
  s.add_development_dependency 'rubocop-rake',     '~> 0.7.0'
  # simplecov >= 1.0 needs Ruby >= 3.2 (>= 1.3 needs Ruby >= 3.3). Allow 0.22 so
  # bundler can resolve a version for Ruby 3.0 and 3.1
  s.add_development_dependency 'simplecov',        '>= 0.22'
end
