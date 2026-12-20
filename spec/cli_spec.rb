require_relative 'spec_helper'
require 'oxidized/script/commands/list-nodes'
require 'stringio'
require 'tempfile'

# stands in for Oxidized::Script: answers a command with "<command> on <host>"
FakeScript = Struct.new(:host) do
  def cmd(command)
    "#{command} on #{host}\n"
  end
end

# stand in for Oxidized models, whose class names are the model names
module FakeModels
  IOS = Class.new
  IOSXR = Class.new
  JunOS = Class.new
end

describe Oxidized::Script::CLI do
  before do
    @argv = ARGV.dup
    @stdin = $stdin
    Oxidized.asetus = Asetus.new(load: false)
    Oxidized::Config.stubs(:load)
  end

  after do
    ARGV.replace @argv
    $stdin = @stdin
  end

  def cli(*args)
    ARGV.replace args
    Oxidized::Script::CLI.new
  end

  # the node source: core1 (ios) and core2 (junos) in group core, edge1 (ios)
  # and edge2 (iosxr) in group edge
  def stub_source
    node = Struct.new(:name, :group, :model)
    Oxidized::Nodes.stubs(:new).returns([node.new('core1', 'core', FakeModels::IOS.new),
                                         node.new('core2', 'core', FakeModels::JunOS.new),
                                         node.new('edge1', 'edge', FakeModels::IOS.new),
                                         node.new('edge2', 'edge', FakeModels::IOSXR.new)])
  end

  def stub_devices(*hosts, failing: [])
    hosts.each do |host|
      Oxidized::Script.stubs(:new).with(has_entry(:host, host)).returns(FakeScript.new(host))
    end
    failing.each do |host|
      Oxidized::Script.stubs(:new).with(has_entry(:host, host))
                      .raises(Oxidized::Script::NoConnection, 'unable to connect')
    end
  end

  describe 'option parsing' do
    it 'runs on one node at a time by default' do
      _(cli('-n', 'a,b', 'show').instance_variable_get(:@threads)).must_equal 1
    end

    it 'lists the commands (--list-models, --list-nodes) in name order' do
      names = Oxidized::Script::CLI.allocate.send(:load_dynamic).map { |cmd| cmd[:name] }

      _(names).must_equal names.sort
      _(names).must_include 'list-nodes'
    end

    it 'prints the usage for --help and exits' do
      assert_output(/Usage: oxs/) { assert_raises(SystemExit) { cli('--help') } }
    end

    it 'rejects unknown options' do
      assert_raises(Slop::UnknownOption) { cli('--bogus', 'r1', 'show') }
    end

    it 'passes --terse to --list-nodes' do
      Oxidized::Script::Command::ListNodes.expects(:run).with { |opts| opts[:opts][:terse] }
      assert_raises(SystemExit) { cli('--list-nodes', '--terse') }
    end

    it 'never lets oxs clean obsolete nodes from the output' do
      Oxidized.config.output.clean_obsolete_nodes = true
      cli('r1', 'show version')

      _(Oxidized.config.output.clean_obsolete_nodes?).must_equal false
    end

    it 'sets ssh_no_exec when commands come from a file' do
      Tempfile.create('cmds') do |file|
        cli('-x', file.path, 'r1')
      end

      _(Oxidized.config.vars.ssh_no_exec).must_equal true
    end
  end

  describe 'validation' do
    it 'requires a host' do
      err = assert_raises(Oxidized::Script::CLI::NothingToDo) { cli }
      _(err.message).must_equal 'no host given'
    end

    it 'requires a command or -x' do
      err = assert_raises(Oxidized::Script::CLI::NothingToDo) { cli('r1') }
      _(err.message).must_equal 'nothing to do, give command or -x'
    end

    it 'rejects --nodes without node names' do
      err = assert_raises(Oxidized::Script::CLI::CLIError) { cli('--nodes', ',,,', 'show') }
      _(err.message).must_match(/without any node names/)
    end

    it 'rejects --nodes combined with --group' do
      err = assert_raises(Oxidized::Script::CLI::CLIError) { cli('--nodes', 'r1', '--group', 'core', 'show') }
      _(err.message).must_match(/cannot be combined/)
    end

    it 'fails when the selection matches no hosts' do
      stub_source
      err = assert_raises(Oxidized::Script::CLI::NothingToDo) { cli('--group', 'nosuchgroup', 'show') }
      _(err.message).must_equal 'nothing to do, no hosts matched'
    end
  end

  describe 'host selection with --dryrun' do
    before { stub_source }

    it 'selects hosts by --group' do
      assert_output("core1\ncore2\n") { assert_raises(SystemExit) { cli('--dryrun', '--group', 'core') } }
    end

    it 'selects hosts by --regex' do
      assert_output("core2\nedge1\nedge2\n") { assert_raises(SystemExit) { cli('--dryrun', '--regex', '2$|^edge') } }
    end

    it 'selects hosts by --ostype, ignoring case' do
      assert_output("core1\nedge1\n") { assert_raises(SystemExit) { cli('--dryrun', '--ostype', 'IOS') } }
    end

    it 'matches --ostype against the whole model name only' do
      assert_output("edge2\n") { assert_raises(SystemExit) { cli('--dryrun', '--ostype', 'iosxr') } }
      assert_output('') { assert_raises(SystemExit) { cli('--dryrun', '--ostype', 'os') } }
    end

    it 'treats --ostype as a model name, not a regex' do
      assert_output('') { assert_raises(SystemExit) { cli('--dryrun', '--ostype', 'ios|junos') } }
    end

    it 'selects several models with --ostype repeated or comma-separated' do
      assert_output("core1\ncore2\nedge1\n") do
        assert_raises(SystemExit) { cli('--dryrun', '-o', 'ios', '-o', 'junos') }
      end
      assert_output("core2\nedge2\n") { assert_raises(SystemExit) { cli('--dryrun', '-o', ' junos, iosxr ') } }
    end

    it 'refuses --ostype without any model names' do
      err = assert_raises(Oxidized::Script::CLI::CLIError) { cli('--ostype', ',', 'show') }
      _(err.message).must_equal '--ostype given without any model names'
    end

    it 'combines --group and --ostype' do
      assert_output("core1\n") { assert_raises(SystemExit) { cli('--dryrun', '-g', 'core', '-o', 'ios') } }
    end

    it 'refuses --dryrun without --group, --nodes, --regex or --ostype' do
      Oxidized::Nodes.expects(:new).never
      err = assert_raises(Oxidized::Script::CLI::CLIError) { cli('--dryrun', 'r1') }
      _(err.message).must_match(/--dryrun needs/)
    end

    it 'uses --nodes as given, stripped and without duplicates, without loading the source' do
      Oxidized::Nodes.expects(:new).never
      assert_output("a\nb\nc\n") { assert_raises(SystemExit) { cli('--dryrun', '-n', 'a, b,,a', '--nodes', 'c') } }
    end
  end

  describe 'single host' do
    it 'does not load the node source' do
      Oxidized::Nodes.expects(:new).never
      cli('-m', 'ios', 'r1', 'show version')
    end

    it 'prints the command output' do
      stub_devices('r1')
      assert_output("show version on r1\n") { cli('r1', 'show version').run }
    end

    it 'passes options through to Oxidized::Script' do
      Oxidized::Script.expects(:new).with(has_entries(host: 'r1', model: 'ios', username: 'u', timeout: 5))
                      .returns(stub(cmd: "ok\n"))
      assert_output("ok\n") { cli('-m', 'ios', '-u', 'u', '-t', '5', 'r1', 'show version').run }
    end

    it 'runs every line of the commands file' do
      stub_devices('r1')
      $stdin = StringIO.new("show clock\nshow version\n")

      assert_output("show clock on r1\nshow version on r1\n") { cli('-x', '-', 'r1').run }
    end
  end

  # These run each host in a forked child, so output is captured at the file
  # descriptor level and only the parent's assertions are checked.
  describe 'multiple hosts' do
    it 'runs the command on every --nodes host' do
      stub_devices('a', 'b')
      out, = capture_subprocess_io { cli('-n', 'a,b', 'show version').run }

      _(out).must_include "Running commands on a:\nshow version on a\n"
      _(out).must_include "Running commands on b:\nshow version on b\n"
    end

    it 'runs the command on every host of a group' do
      stub_source
      stub_devices('core1', 'core2')
      out, = capture_subprocess_io { cli('--group', 'core', 'show version').run }

      _(out.scan(/^Running commands on (\S+):/).flatten.sort).must_equal %w[core1 core2]
    end

    it 'sends commands read from stdin to every host' do
      stub_devices('a', 'b', 'c')
      $stdin = StringIO.new("show clock\n")
      out, = capture_subprocess_io { cli('-n', 'a,b,c', '-r', '3', '-x', '-').run }

      _(out.scan(/^show clock on (\S+)$/).flatten.sort).must_equal %w[a b c]
    end

    it 'reports failed hosts on stderr and raises NodeFailure' do
      stub_devices('a', 'c', failing: ['b'])
      err = nil
      out, stderr = capture_subprocess_io do
        err = assert_raises(Oxidized::Script::CLI::NodeFailure) { cli('-n', 'a,b,c', 'show version').run }
      end

      _(err.message).must_equal 'failed on 1 of 3 nodes'
      _(stderr).must_include "We had the following error on node b:\nunable to connect"
      _(out).wont_include 'node b'
    end

    it 'treats --threads 0 as 1' do
      stub_devices('a', 'b')
      out, = capture_subprocess_io { cli('-n', 'a,b', '-r', '0', 'show version').run }

      _(out.scan(/^Running commands on (\S+):/).flatten.sort).must_equal %w[a b]
    end
  end
end
