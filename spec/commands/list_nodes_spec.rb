require_relative '../spec_helper'
require 'oxidized/script/commands/list-nodes'

module ListNodesSpec
  # stands in for an Oxidized model, whose class name is the model name
  IOS = Class.new

  # stands in for Oxidized::Node, which keeps everything, credentials
  # included, in instance variables
  class Node
    attr_reader :name, :ip, :group, :model, :input, :timeout

    def initialize
      @name    = 'r1'
      @ip      = '192.0.2.1'
      @group   = 'core'
      @model   = IOS.new
      @input   = [String]
      @timeout = 20
      @auth    = { username: 'admin', password: 'S3cret' }
      @vars    = { 'enable' => 'En4ble' }
    end
  end
end

describe Oxidized::Script::Command::ListNodes do
  before do
    Oxidized.asetus = Asetus.new(load: false)
    # the hooks must be set up before the source is loaded
    Oxidized::HookManager.expects(:from_config)
    Oxidized::Nodes.stubs(:new).returns([ListNodesSpec::Node.new])
  end

  it 'lists the IP address, group, model, inputs and timeout of each node' do
    out, = capture_io { Oxidized::Script::Command::ListNodes.run(opts: {}) }

    _(out).must_equal <<~LIST
      r1:
                ip => 192.0.2.1
             group => core
             model => ListNodesSpec::IOS
             input => [String]
           timeout => 20
    LIST
  end

  it 'does not print credentials' do
    out, = capture_io { Oxidized::Script::Command::ListNodes.run(opts: {}) }

    _(out).wont_match(/S3cret|En4ble|admin|auth|vars/)
  end

  it 'lists only the names with --terse' do
    out, = capture_io { Oxidized::Script::Command::ListNodes.run(opts: { terse: true }) }

    _(out).must_equal "1 - r1\n"
  end
end
