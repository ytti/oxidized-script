module Oxidized
  class Script
    # Runs a block for each item in a forked child process, at most `limit` at a
    # time, and prints each child's output in one piece when the child finishes,
    # so output from children running in parallel is never interleaved.
    #
    # Each child writes its output to a pipe, and only the parent writes to `out`.
    # The parent must never block on a single child: it waits with IO.select
    # until any pipe has data or a child has exited, takes only what is
    # available, reaps children without waiting for them, and goes back to
    # starting children and reading the other pipes. A child may therefore
    # produce its output in as many writes as it likes (e.g. command by command)
    # and take as long as it likes, without holding up the other children.
    class Forker
      # @param limit [Integer] maximum number of children running at once; values below 1 are treated as 1
      # @param verbose [Boolean] print "Forking <item>" when a child is started
      # @param out [IO] where the children's output is written
      # @param stop_grace [Numeric] seconds children get to exit after SIGTERM if run is left early
      def initialize(limit:, verbose: false, out: $stdout, stop_grace: 5)
        @limit      = [limit.to_i, 1].max
        @verbose    = verbose
        @out        = out
        @stop_grace = stop_grace
      end

      # Yields each item and the IO to write its output to, in a forked child.
      # A child that raises or exits non-zero counts as failed. If run raises
      # (e.g. because the output cannot be written), the children still running
      # are stopped.
      # @return [Integer] number of children that failed
      def run(items)
        # set before anything that can raise, as the ensure clause uses them
        running = {} # pipe reader => [child pid, output received so far]
        exiting = [] # pids of children whose pipe is closed but which have not been reaped yet
        done    = false
        @out.sync = true
        pending = items.dup
        failed  = 0
        # SIGCHLD only wakes up IO.select below, which then reaps whatever has exited
        wakeup, wakeup_writer = IO.pipe
        previous_handler = trap('CHLD') { wakeup_writer.write_nonblock('.', exception: false) }

        until pending.empty? && running.empty? && exiting.empty?
          # a child counts against the limit until it has been reaped
          while running.size + exiting.size < @limit && (item = pending.shift)
            @out.puts "Forking #{item}" if @verbose
            reader, writer = IO.pipe
            pid = fork do
              reader.close
              begin
                yield item, writer
              ensure
                # flush, don't close: the pipe then normally reaches EOF only when the
                # child exits, so it can usually be reaped straight away
                writer.flush unless writer.closed?
              end
            end
            # close the parent's write end, or the reader never sees EOF
            writer.close
            running[reader] = [pid, +'']
          end

          # wait for output from any child, or for a child to exit
          ready, = IO.select([wakeup, *running.keys])
          wakeup.read_nonblock(4096, exception: false) if ready.delete(wakeup)
          ready.each do |reader|
            pid, output = running[reader]
            # never a blocking read: the parent must not wait on one child
            chunk = reader.read_nonblock(65_536, exception: false)
            next if chunk == :wait_readable

            if chunk
              output << chunk
            else
              reader.close
              running.delete reader
              exiting << pid
              @out.write output
            end
          end

          # reap children that have exited, without waiting for any of them
          exiting.reject! do |pid|
            _pid, status = Process.waitpid2(pid, Process::WNOHANG)
            failed += 1 if status && !status.success?
            status
          end
        end
        done = true
        failed
      ensure
        # leaving early (e.g. the output could not be written): there is nobody left to
        # deliver the children's output to, so stop them rather than leave them running
        stop_children(running.values.map(&:first) + exiting, running.keys) unless done
        trap('CHLD', previous_handler || 'DEFAULT') if wakeup_writer
        [wakeup, wakeup_writer].each { |io| io&.close }
      end

      private

      # Asks the children to stop, gives them a few seconds to exit, then kills
      # those that are left, and reaps them all.
      def stop_children(pids, readers)
        readers.each(&:close)
        signal_children 'TERM', pids
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + @stop_grace
        until pids.empty? || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
          pids = pids.reject { |pid| reaped? pid }
          sleep 0.05 unless pids.empty?
        end
        signal_children 'KILL', pids
        pids.each { |pid| reaped? pid, 0 } # killed, so this returns promptly
      end

      def signal_children(signal, pids)
        pids.each do |pid|
          Process.kill signal, pid
        rescue Errno::ESRCH
          nil # already gone
        end
      end

      # reaps the child if it has exited (waits for it if flags is 0)
      def reaped?(pid, flags=Process::WNOHANG)
        !Process.waitpid(pid, flags).nil?
      rescue Errno::ECHILD
        true # already reaped
      end
    end
  end
end
