require 'bundler/gem_tasks'
require 'rake/testtask'

# Integrate Rubocop if available
begin
  require 'rubocop/rake_task'

  RuboCop::RakeTask.new
rescue LoadError
  task :rubocop do
    puts 'Install rubocop to run its rake tasks'
  end
end

gemspec = Gem::Specification.load(Dir['*.gemspec'].first)
gemfile = [gemspec.name, gemspec.version].join('-') + '.gem'

desc 'Validate gemspec'
task :gemspec do
  gemspec.validate
end

desc 'Run minitest'
task :test do
  Rake::TestTask.new do |t|
    t.libs << 'spec'
    t.test_files = FileList['spec/**/*_spec.rb']
    t.ruby_opts = ['-W:deprecated']
    # Don't display warnings from code in the oxidized gem
    t.warning = false
    t.verbose = false
  end
end

# normalise file permissions before bundler's build task packages the gem
Rake::Task['build'].enhance [:chmod]

desc 'Remove gems'
task :clean do
  FileUtils.rm_rf 'pkg'
end

desc 'Tag the release'
task :tag do
  sh "git tag -a #{gemspec.version} -m 'Release #{gemspec.version}'"
end

desc 'Push the built gem to rubygems'
task :push do
  sh "gem push pkg/#{gemfile}"
end

# bundler/gem_tasks would tag "v<version>"; oxidized-script tags without the "v"
Rake::Task['release'].clear
desc 'Disabled: use rake build, tag and push'
task :release do
  abort "To release #{gemspec.version}: rake build tag push, then git push origin #{gemspec.version}"
end

desc 'Normalise file permissions'
task :chmod do
  xbit = %w[
    bin/oxs
  ]
  dirs = []
  %x(git ls-files -z).split("\x0").reject { |f| f.match(/^(test|spec|features)\//) }.each do |file|
    dirs.push(File.dirname(file))
    xbit.include?(file) ? File.chmod(0o0755, file) : File.chmod(0o0644, file)
  end
  dirs.sort.uniq.each { |dir| File.chmod(0o0755, dir) }
end

task default: [:rubocop, :test]
