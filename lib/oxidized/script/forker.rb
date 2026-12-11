module Oxidized
  class Script
    # Runs a block for each item in a forked child process, at most `limit` at a
    # time, and prints each child's output in one piece when the child finishes,
    # so output from children running in parallel is never interleaved.
    #
    # Each child writes its output to a pipe, and only the parent writes to `out`.
    # The parent must never block on a single child: it waits with IO.select
    # until any pipe has data, takes only what is available, and goes back to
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
        failed  = 0

        until pending.empty? && running.empty?
          while running.size < @limit && (item = pending.shift)
            @out.puts "Forking #{item}" if @verbose
            reader, writer = IO.pipe
            pid = fork do
              reader.close
              begin
                yield item, writer
              ensure
                # flush, don't close: the pipe then reaches EOF only when the child
                # exits (after its at_exit handlers), so reaping it below is immediate
                writer.flush
              end
            end
            # close the parent's write end, or the reader never sees EOF
            writer.close
            running[reader] = [pid, +'']
          end

          IO.select(running.keys).first.each do |reader|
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
              _pid, status = Process.waitpid2 pid
              failed += 1 unless status.success?
            end
          end
        end
        failed
      end
    end
  end
end
