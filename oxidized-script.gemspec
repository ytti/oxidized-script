Gem::Specification.new do |s|
  s.name              = 'oxidized-script'
  s.version           = '0.7.0'
  s.licenses          = %w[Apache-2.0]
  s.platform          = Gem::Platform::RUBY
  s.authors           = ['Saku Ytti']
  s.email             = %w[saku@ytti.fi]
  s.homepage          = 'http://github.com/ytti/oxidized-script'
  s.summary           = 'cli + library for scripting network devices'
  s.description       = 'rancid clogin-like script to push configs to devices + library interface to do same'
  s.files             = %x(git ls-files -z).split("\x0").reject { |f| f.start_with?('spec/') }
  s.executables       = %w[oxs]
  s.require_path      = 'lib'

  s.metadata['rubygems_mfa_required'] = 'true'

  s.required_ruby_version = '>= 3.0'

  s.add_dependency 'oxidized',    '>= 0.38', '< 2'
  s.add_dependency 'slop',        '~> 4.6'

  # Development dependencies follow oxidized's oxidized.gemspec.
  s.add_development_dependency 'minitest',         '>= 5.18', '<7'
  s.add_development_dependency 'mocha',            '>= 2.1', '<4'
  s.add_development_dependency 'rake',             '~> 13.0'
  s.add_development_dependency 'rubocop',          '~> 1.93.0'
  s.add_development_dependency 'rubocop-minitest', '~> 0.41.0'
  s.add_development_dependency 'rubocop-rake',     '~> 0.7.0'
  s.add_development_dependency 'rubocop-sequel',   '~> 0.4.0'
  # simplecov >= 1.0 needs Ruby >= 3.2 (>= 1.3 needs Ruby >= 3.3). Allow 0.22 so
  # bundler can resolve a version for Ruby 3.0 and 3.1
  s.add_development_dependency 'simplecov',        '>= 0.22'
end
