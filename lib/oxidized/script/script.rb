#!/usr/bin/env ruby

module Oxidized
  require 'oxidized'
  require_relative 'command'
  class Script
    attr_reader :model

    class ScriptError   < OxidizedError; end
    class NoNode        < ScriptError;   end
    class InvalidOption < ScriptError;   end
    class NoConnection  < ScriptError
      attr_accessor :node_error
    end


    # @param [String] command command to be sent
    # @return [String] output for command
    def cmd command
      out = ''
      out += "## HOST - #{@host}\n" if @verbose
      out += "## OXS - #{command}\n" if @verbose
      cmd_out = @model.cmd command
      out += cmd_out if cmd_out
      out
    end

    # disconnects from ssh/telnet session
    # @return [void]
    def disconnect
      @input.disconnect_cli
    end
    alias_method :close, :disconnect

    private

    # @param [Hash] opts options for Oxidized::Script
    # @option opts [String]  :host      @hostname or ip address for Oxidized::Node
    # @option opts [String]  :model     node model (ios, junos etc) if defined, nodes are not loaded from source
    # @option opts [String]  :ostype	OS Type (ios, junos, etc)
    # @option opts [Fixnum]  :timeout   oxidized timeout
    # @option opts [String]  :username  username for login
    # @option opts [String]  :passsword password for login
    # @option opts [String]  :enable    enable password to use
    # @option opts [String]  :community community to use for discovery
    # @option opts [String]  :protocols protocols to use to connect, default "ssh ,telnet"
    # @option opts [boolean] :verbose   extra output, e.g. show command given in output
    # Oxidized loads its configuration on first use. To load it differently,
    # call Oxidized::Config.load before creating the object.
    # @yieldreturn [self] if called in block, returns self and disconnnects session after exiting block
    # @return [void]
    def initialize opts, &block
      opts        = opts.dup # leave the caller's hash alone
      @host       = opts.delete :host
      model       = opts.delete :model
      ostype      = opts.delete :ostype
      timeout     = opts.delete :timeout
      username    = opts.delete :username
      password    = opts.delete :password
      enable      = opts.delete :enable
      community   = opts.delete :community
      group       = opts.delete :group
      @verbose    = opts.delete :verbose
      protocols   = opts.delete :protocols
      raise InvalidOption, "#{opts} not recognized" unless opts.empty?

      @@oxi ||= false
      if not @@oxi
        Oxidized.mgr = Manager.new
        Oxidized.hooks = HookManager.from_config(Oxidized.config)
        @@oxi = true
      end

      @node = if model
                Node.new(:name=>@host, :model=>model)
              else
                Nodes.new(:node=>@host).first
              end
      if not @node
        begin
          require 'corona'
          community ||= Corona::CFG.community
        rescue LoadError
          raise NoNode, 'node not found'
        end
        node = Corona.poll :host=>@host, :community=>community
        raise NoNode, 'node not found' unless node
        @node = Node.new :name=>@host, :model=>node[:model]
      end
      # Node has no writer for its timeout, which it resolves when it is built,
      # giving a group or model timeout priority over the global one
      @node.instance_variable_set(:@timeout, timeout) if timeout
      # the same for its inputs
      @node.instance_variable_set(:@input, inputs(protocols)) if protocols
      override_credentials(username, password) if username || password
      # node vars take priority over group, model and global vars
      @node.vars['enable'] = enable if enable
      @model = @node.model
      @input = nil
      connect
      if block_given?
        yield self
        disconnect
      end
    end

    # the input classes for protocols such as "ssh, telnet", loaded as
    # Oxidized::Node loads them
    def inputs(protocols)
      names = protocols.split(',').map(&:strip).reject(&:empty?)
      raise InvalidOption, 'no protocols given' if names.empty?

      names.map do |name|
        unless Oxidized.mgr.input[name]
          Oxidized.mgr.add_input(name) || raise(InvalidOption, "protocol #{name} not found")
        end
        Oxidized.mgr.input[name]
      end
    end

    # Oxidized with credentials lists (ytti/oxidized#3993) sets them with
    # Node#credentials=, older versions with auth[:username] and auth[:password]
    def override_credentials(username, password)
      if @node.respond_to?(:credentials=)
        @node.credentials = [[username || @node.username, password || @node.password]]
      else
        @node.auth[:username] = username if username
        @node.auth[:password] = password if password
      end
    end

    def connect
      node_error = {}
      @node.input.each do |input|
        begin
          @node.model.input = input.new
          @node.model.input.connect @node
          break
        rescue => error
          node_error[input] = error
        end
      end
      @input = @node.model.input
      err = NoConnection.new
      err.node_error = node_error
      raise err, connect_error_message(node_error) unless @input.connected?
      @input.connect_cli
    end

    # "unable to connect", then why each input failed, e.g.
    #   ssh: Net::SSH::AuthenticationFailed: admin
    def connect_error_message(node_error)
      reasons = node_error.map do |input, error|
        "\n  #{input.to_s.split('::').last.downcase}: #{error.class}: #{error.message}"
      end
      "unable to connect#{reasons.join}"
    end
  end
end
