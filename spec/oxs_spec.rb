require_relative 'spec_helper'
require 'open3'
require 'rbconfig'
require 'tmpdir'

# runs bin/oxs in a child process, with an Oxidized configuration whose
# node source has one node, r1
describe 'bin/oxs' do
  before do
    @home = Dir.mktmpdir
    File.write(File.join(@home, 'router.db'), "r1:ios\n")
  end

  after do
    FileUtils.remove_entry(@home)
  end

  def write_config(debug: false)
    File.write(File.join(@home, 'config'), <<~CONFIG)
      ---
      debug: #{debug}
      source:
        default: csv
        csv:
          file: #{File.join(@home, 'router.db')}
          delimiter: !ruby/regexp /:/
          map:
            name: 0
            model: 1
      output:
        default: file
        file:
          directory: #{File.join(@home, 'configs')}
    CONFIG
  end

  # returns stderr and the exit status
  def oxs(*args)
    oxs = File.expand_path('../bin/oxs', __dir__)
    lib = File.expand_path('../lib', __dir__)
    env = { 'OXIDIZED_HOME' => @home }
    _out, err, status = Open3.capture3(env, RbConfig.ruby, '-I', lib, oxs, *args)
    [err, status.exitstatus]
  end

  describe 'with an invalid option, before the configuration is loaded' do
    it 'prints only the error' do
      write_config
      err, status = oxs('--bogus')
      _(err).must_equal "unknown option `--bogus'\n"
      _(status).must_equal 1
    end

    it 'does not load the configuration' do
      err, status = oxs('--bogus')
      _(err).must_equal "unknown option `--bogus'\n"
      _(status).must_equal 1
      _(File.exist?(File.join(@home, 'config'))).must_equal false
    end

    it 'shows the backtrace with --debug' do
      write_config
      err, status = oxs('--debug', '--bogus')
      _(err).must_match(/unknown option `--bogus' \(Slop::UnknownOption\)/)
      _(err).wont_match(/NameError/)
      _(status).must_equal 1
    end
  end

  describe 'with an error after the configuration is loaded' do
    it 'prints only the error' do
      write_config
      err, status = oxs('nosuch', 'show')
      _(err).must_equal "node not found\n"
      _(status).must_equal 1
    end

    it 'shows the backtrace with -d combined with other short options' do
      write_config
      err, status = oxs('-dv', 'nosuch', 'show')
      _(err).must_match(/node not found \(Oxidized::Script::NoNode\)/)
      _(status).must_equal 1
    end

    it 'shows the backtrace with debug set in the configuration' do
      write_config(debug: true)
      err, status = oxs('nosuch', 'show')
      _(err).must_match(/node not found \(Oxidized::Script::NoNode\)/)
      _(status).must_equal 1
    end
  end
end
