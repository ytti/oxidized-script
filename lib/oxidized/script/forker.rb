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
      def initialize(limit:, verbose: false, out: $stdout)
        @limit   = [limit.to_i, 1].max
        @verbose = verbose
        @out     = out
      end

      # Yields each item and the IO to write its output to, in a forked child.
      # A child that raises or exits non-zero counts as failed.
      # @return [Integer] number of children that failed
      def run(items)
        @out.sync = true
        pending = items.dup
        running = {} # pipe reader => [child pid, output received so far]
        exiting = [] # pids of children whose pipe is closed but which have not been reaped yet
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
              @out.write output
              exiting << pid
            end
          end

          # reap children that have exited, without waiting for any of them
          exiting.reject! do |pid|
            _pid, status = Process.waitpid2(pid, Process::WNOHANG)
            failed += 1 if status && !status.success?
            status
          end
        end
        failed
      ensure
        trap('CHLD', previous_handler || 'DEFAULT') if wakeup_writer
        [wakeup, wakeup_writer].each { |io| io&.close }
      end
    end
  end
end
