module Oxidized
  require_relative 'script'
  require_relative 'forker'
  require 'slop'

  class Script
    class CLI
      attr_accessor :cmd_class
      class CLIError < ScriptError; end
      class NothingToDo < ScriptError; end
      class NodeFailure < ScriptError; end

      def run
        if multi_host?
          forker = Forker.new(limit: @threads, verbose: @verbose)
          failed = forker.run(@hosts) { |node, out| run_node node, out }
          raise NodeFailure, "failed on #{failed} of #{@hosts.size} nodes" if failed.positive?
        else
          connect
          if @opts[:commands]
            puts run_commands
          elsif @cmd
            puts @oxs.cmd @cmd
          end
        end
      end

      private

      # runs in a child forked by Forker; output goes to the pipe, errors to stderr
      def run_node node, out
        @host = node
        connect
        output = @opts[:commands] ? run_commands : @oxs.cmd(@cmd)
        out.puts "Running commands on #{node}:\n#{output}"
      rescue => error
        warn "We had the following error on node #{node}:\n#{error}"
        exit 1
      end

      def initialize
        @args, @opts = opts_parse load_dynamic

        Config.load(@opts)
        # loading the full node list would otherwise delete backups of nodes missing from the source
        Oxidized.config.output.clean_obsolete_nodes = false

        if @opts[:commands]
          Oxidized.config.vars.ssh_no_exec = true
        end

        if @cmd_class
          @cmd_class.run :args=>@args, :opts=>@opts, :host=>@host, :cmd=>@cmd
          exit 0
        else
          raise CLIError, '--nodes given without any node names' if @opts.nodes? and @nodes.empty?
          raise CLIError, '--ostype given without any model names' if @opts.ostype? and @ostypes.empty?
          if @nodes.any? and (@group or @regex or @ostypes.any?)
            raise CLIError, '--nodes cannot be combined with --group, --regex or --ostype'
          end
          if @dryrun and not multi_host?
            raise CLIError, '--dryrun needs --group, --nodes, --regex or --ostype'
          end
          if multi_host?
            @cmd = @args.shift
          else
            @host = @args.shift
            @cmd  = @args.shift if @args
          end
          @oxs  = nil
          raise NothingToDo, 'no host given' if not @host and not multi_host?
          if @dryrun
            puts get_hosts
            exit
          end
          raise NothingToDo, 'nothing to do, give command or -x' if not @cmd and not @opts[:commands]
          if multi_host?
            # only the multi-host modes need the full node list
            @hosts = get_hosts
            raise NothingToDo, 'nothing to do, no hosts matched' if @hosts.empty?
          end

          # read once, before run forks, so every node gets the commands (stdin can only be read once)
          @command_lines = read_commands @opts[:commands] if @opts[:commands]
        end
      end

      def opts_parse cmds
        opts = Slop.parse do |opt|
          opt.banner = "Usage: oxs [options] hostname [command]\n       " \
                       'oxs [options] {-g group | -n nodes | --regex regex | -o ostype} [command]'
          opt.on '-h', '--help', 'show usage' do
            puts opt
            exit
          end
          opt.string '-m', '--model',     'host model (ios, junos, etc), otherwise discovered from Oxidized source'
          opt.array '-o', '--ostype',     'comma-separated list of models (ios, junos, etc), can be repeated'
          opt.string '-x', '--commands',  'file of commands to send, one per line; - reads standard input'
          opt.string '-u', '--username',  'username to use'
          opt.string '-p', '--password',  'password to use'
          opt.int '-t', '--timeout',   'timeout in seconds'
          opt.string '-e', '--enable',    'enable password to use'
          opt.string '-c', '--community', 'snmp community to use for discovery'
          opt.string '-g', '--group',     'group of nodes to run commands on, as in the Oxidized source'
          opt.array '-n', '--nodes',      'comma-separated list of nodes to run commands on, can be repeated'
          opt.int '-r', '--threads',   'number of nodes to run commands on at the same time', default: 1
          opt.string       '--regex',    'run on the nodes whose name matches this regular expression'
          opt.on       '--dryrun',    'list the nodes the command would be run on, without running it'
          opt.string       '--protocols','protocols to use, default "ssh, telnet"'
          opt.on       '--no-trim',   "don't remove the newline from the end of each command in the -x file"
          opt.on '-v',  '--verbose',   'verbose output, e.g. show commands sent'
          opt.on '-d',  '--debug',     'show a backtrace when oxs fails'
          opt.on       '--terse',     'with --list-nodes, list only the node names'

          cmds.each do |cmd|
            if cmd[:class].respond_to? :cmdline
              cmd[:class].cmdline opt, self
            else
              opt.on "--" + cmd[:name], cmd[:description] do
                @cmd_class = cmd[:class]
              end
            end
          end
        end
        @group = opts[:group]
        # model names as in the Oxidized configuration, which ignores case
        @ostypes = opts[:ostype].map { |ostype| ostype.strip.downcase }.reject(&:empty?).uniq
        @threads = opts[:threads]
        @verbose = opts[:verbose]
        @dryrun = opts[:dryrun]
        @regex = opts[:regex]
        @nodes = opts[:nodes].map(&:strip).reject(&:empty?).uniq
        [opts.arguments, opts]
      end

      def multi_host?
        @group or @regex or @ostypes.any? or @nodes.any?
      end

      def connect
        opts = {}
        opts[:host]     = @host
        [:model, :username, :password, :timeout, :enable, :verbose, :community, :protocols].each do |key|
          opts[key] = @opts[key] if @opts[key]
        end
        @oxs = Script.new opts
      end

      def read_commands file
        file == '-' ? $stdin.readlines : File.readlines(file)
      end

      def run_commands
        out = ''
        @command_lines.each do |line|
          # line.sub!(/\\n/, "\n") # treat escaped newline as newline
          line = line.chomp unless @opts["no-trim"]
          out += @oxs.cmd line
        end
        out
      end

      def load_dynamic
        cmds = []
        files = File.dirname __FILE__
        files = File.join files, 'commands', '*.rb'
        files = Dir.glob files
        files.each { |file| require_relative file }
        Script::Command.constants.each do |cmd|
          next if cmd == :Base
          cmd = Script::Command.const_get cmd
          name = cmd.const_get :Name
          desc = cmd.const_get :Description
          cmds << { class: cmd, name: name, description: desc }
        end
        # Module#constants has no fixed order, so --help would list the commands in
        # an order that can change with unrelated code changes
        cmds.sort_by { |cmd| cmd[:name] }
      end

      def get_hosts
        return @nodes if @nodes.any?

        puts "running list for hosts" if @verbose
        if @group
          puts " - in group: #{@group}" if @verbose
        end
        if @ostypes.any?
          puts " - (and) of model: #{@ostypes.join(', ')}" if @verbose
        end
        if @regex
          puts " - (and) matching: #{@regex}" if @verbose
        end
        Oxidized.mgr = Manager.new
        Oxidized.hooks = HookManager.from_config(Oxidized.config)
        out = []
        loop_verbose = false # turn on/off verbose output for the following loop
        Nodes.new.each do |node|
          if @group
            puts " ... checking if #{node.name} in group: #{@group}, node group is: #{node.group}" if loop_verbose
            next unless @group == node.group
          end
          if @ostypes.any?
            # Oxidized finds a model's class by its name, ignoring case: IOS for ios
            model = node.model.class.name.split('::').last.downcase
            msg = " ... checking if #{node.name} is of model: #{@ostypes.join(', ')}, node model is: #{model}"
            puts msg if loop_verbose
            next unless @ostypes.include?(model)
          end
          if @regex
            puts " ... checking if if #{node.name} matching: #{@regex}" if loop_verbose
            next unless node.name.match(/#{@regex}/)
          end
          out << node.name
        end
        out
      end

    end
  end
end
