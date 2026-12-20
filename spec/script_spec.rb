require_relative 'spec_helper'

# stands in for an Oxidized input (ssh, telnet, ...); never opens a connection
class FakeInput
  def connect(_node)
    @connected = true
  end

  def connected?
    @connected == true
  end

  def connect_cli; end

  def disconnect_cli; end
end

class FailingInput < FakeInput
  def connect(_node)
    raise 'connection refused'
  end
end

class TimingOutInput < FakeInput
  def connect(_node)
    raise Timeout::Error, 'execution expired'
  end
end

# stands in for an Oxidized model: answers a command with "<command> output"
FakeModel = Struct.new(:input) do
  def cmd(command)
    "#{command} output\n"
  end
end

FakeNode = Struct.new(:auth, :input, :model, :vars)

# stands in for Oxidized::Manager: knows the telnet input, which it loads on request
FakeManager = Struct.new(:input) do
  def add_input(name)
    input[name] = TimingOutInput if name == 'telnet'
  end
end
# Oxidized with credentials lists: Node#credentials=, #username, #password
FakeListNode = Struct.new(:credentials, :username, :password, :input, :model, :vars)

describe Oxidized::Script do
  before do
    Oxidized.asetus = Asetus.new(load: false)
    @node = FakeNode.new({ username: 'source-user', password: 'source-pass' }, [FakeInput], FakeModel.new, {})
  end

  it 'runs a command on a node from the source' do
    Oxidized::Nodes.expects(:new).with({ node: 'r1' }).returns([@node])

    _(Oxidized::Script.new(host: 'r1').cmd('show version')).must_equal "show version output\n"
  end

  it 'builds the node from --model without using the source' do
    Oxidized::Nodes.expects(:new).never
    Oxidized::Node.expects(:new).with({ name: 'r1', model: 'ios' }).returns(@node)

    Oxidized::Script.new(host: 'r1', model: 'ios')
  end

  it 'works without loading the Oxidized configuration first' do
    Oxidized.remove_class_variable(:@@asetus)
    # the first Oxidized::Script sets up the hooks from the configuration
    Oxidized::Script.remove_class_variable(:@@oxi) if Oxidized::Script.class_variable_defined?(:@@oxi)
    # Oxidized loads it on first use; the real Config.load sets Oxidized.asetus
    Oxidized::Config.expects(:load).with { Oxidized.asetus = Asetus.new(load: false) }
    Oxidized::Nodes.stubs(:new).returns([@node])

    _(Oxidized::Script.new(host: 'r1').cmd('show version')).must_equal "show version output\n"
  end

  it 'keeps a configuration that has already been loaded' do
    Oxidized.config.timeout = 42
    Oxidized::Config.expects(:load).never
    Oxidized::Nodes.stubs(:new).returns([@node])
    Oxidized::Script.new(host: 'r1')

    _(Oxidized.config.timeout).must_equal 42
  end

  it 'raises NoNode for a host that is not in the source' do
    Oxidized::Nodes.stubs(:new).returns([])
    # without corona, oxs does not try SNMP discovery; make sure it never does here
    Oxidized::Script.any_instance.stubs(:require).with('corona').raises(LoadError)

    assert_raises(Oxidized::Script::NoNode) { Oxidized::Script.new(host: 'r1') }
  end

  it "does not change the caller's options" do
    Oxidized::Nodes.stubs(:new).returns([@node])
    opts = { host: 'r1', username: 'user', verbose: true }.freeze
    Oxidized::Script.new(opts)

    _(opts).must_equal({ host: 'r1', username: 'user', verbose: true })
  end

  it 'rejects :ostype and :group, which it used to accept and ignore' do
    Oxidized::Nodes.stubs(:new).returns([@node])

    _ { Oxidized::Script.new(host: 'r1', ostype: 'ios') }.must_raise Oxidized::Script::InvalidOption
    _ { Oxidized::Script.new(host: 'r1', group: 'core') }.must_raise Oxidized::Script::InvalidOption
  end

  it 'rejects unknown options' do
    err = assert_raises(Oxidized::Script::InvalidOption) { Oxidized::Script.new(host: 'r1', bogus: 1) }
    _(err.message).must_match(/bogus/)
  end

  it 'overrides the credentials from the source' do
    Oxidized::Nodes.stubs(:new).returns([@node])
    Oxidized::Script.new(host: 'r1', username: 'user', password: 'pass')

    _(@node.auth).must_equal({ username: 'user', password: 'pass' })
  end

  it 'overrides the credentials lists with Node#credentials=' do
    node = FakeListNode.new([%w[source-user source-pass], %w[legacy legacy-pass]], 'source-user', 'source-pass',
                            [FakeInput], FakeModel.new, {})
    Oxidized::Nodes.stubs(:new).returns([node])
    Oxidized::Script.new(host: 'r1', username: 'user', password: 'pass')

    _(node.credentials).must_equal [%w[user pass]]
  end

  it 'keeps the configured password when only the username is given' do
    node = FakeListNode.new([%w[source-user source-pass]], 'source-user', 'source-pass', [FakeInput], FakeModel.new, {})
    Oxidized::Nodes.stubs(:new).returns([node])
    Oxidized::Script.new(host: 'r1', username: 'user')

    _(node.credentials).must_equal [%w[user source-pass]]
  end

  it 'sets the timeout on the node, overriding the configuration' do
    Oxidized::Nodes.stubs(:new).returns([@node])
    Oxidized::Script.new(host: 'r1', timeout: 7)

    _(@node.instance_variable_get(:@timeout)).must_equal 7
    _(Oxidized.config.has_key?('timeout')).must_equal false
  end

  it 'sets the enable password on the node, overriding the source and configuration' do
    @node.vars['enable'] = 'from-source'
    Oxidized::Nodes.stubs(:new).returns([@node])
    Oxidized::Script.new(host: 'r1', enable: 'secret')

    _(@node.vars['enable']).must_equal 'secret'
    _(Oxidized.config.vars.has_key?('enable')).must_equal false
  end

  describe 'with :protocols' do
    before do
      Oxidized::Nodes.stubs(:new).returns([@node])
      Oxidized.stubs(:mgr).returns(FakeManager.new({ 'ssh' => FakeInput }))
      Oxidized::Script.any_instance.stubs(:connect)
    end

    it 'sets the inputs on the node, loading those not loaded yet' do
      oxs = Oxidized::Script.new(host: 'r1', protocols: ' ssh, telnet ')

      _(oxs.instance_variable_get(:@node).instance_variable_get(:@input)).must_equal [FakeInput, TimingOutInput]
    end

    it 'leaves the global configuration alone' do
      Oxidized::Script.new(host: 'r1', protocols: 'telnet')

      _(Oxidized.config.has_key?('input')).must_equal false
    end

    it 'rejects an unknown protocol' do
      err = assert_raises(Oxidized::Script::InvalidOption) { Oxidized::Script.new(host: 'r1', protocols: 'ssh,nosuch') }
      _(err.message).must_equal 'protocol nosuch not found'
    end

    it 'rejects an empty list' do
      err = assert_raises(Oxidized::Script::InvalidOption) { Oxidized::Script.new(host: 'r1', protocols: ' , ') }
      _(err.message).must_equal 'no protocols given'
    end
  end

  it 'adds the host and command to the output when verbose' do
    Oxidized::Nodes.stubs(:new).returns([@node])
    output = Oxidized::Script.new(host: 'r1', verbose: true).cmd('show clock')

    _(output).must_equal "## HOST - r1\n## OXS - show clock\nshow clock output\n"
  end

  it 'falls back to the next input when one fails' do
    @node.input = [FailingInput, FakeInput]
    Oxidized::Nodes.stubs(:new).returns([@node])
    Oxidized::Script.new(host: 'r1')

    _(@node.model.input).must_be_instance_of FakeInput
  end

  it 'stops at the first input that connects' do
    @node.input = [FakeInput, FailingInput]
    Oxidized::Nodes.stubs(:new).returns([@node])
    Oxidized::Script.new(host: 'r1')

    _(@node.model.input).must_be_instance_of FakeInput
  end

  it 'raises NoConnection with the reason for each failed input' do
    @node.input = [FailingInput, TimingOutInput]
    Oxidized::Nodes.stubs(:new).returns([@node])
    err = assert_raises(Oxidized::Script::NoConnection) { Oxidized::Script.new(host: 'r1') }

    _(err.message).must_equal <<~MESSAGE.chomp
      unable to connect
        failinginput: RuntimeError: connection refused
        timingoutinput: Timeout::Error: execution expired
    MESSAGE
    _(err.node_error[FailingInput].message).must_equal 'connection refused'
  end

  it 'disconnects after running a block' do
    Oxidized::Nodes.stubs(:new).returns([@node])
    FakeInput.any_instance.expects(:disconnect_cli)

    Oxidized::Script.new(host: 'r1') { |oxs| _(oxs.cmd('show clock')).must_equal "show clock output\n" }
  end
end
