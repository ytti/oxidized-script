require_relative 'spec_helper'
require 'stringio'
require 'timeout'

# output that fails like stdout whose reader has gone away (e.g. `oxs ... | head`)
class BrokenOutput
  def sync=(_value); end

  def puts(*); end

  def write(*)
    raise Errno::EPIPE
  end
end

describe Oxidized::Script::Forker do
  before do
    @out = StringIO.new
  end

  # fail instead of hanging if the parent loop never finishes
  def run_forker(items, limit: 2, verbose: false, out: @out, stop_grace: 5, &block)
    Timeout.timeout(30) do
      Oxidized::Script::Forker.new(limit: limit, verbose: verbose, out: out, stop_grace: stop_grace)
                              .run(items, &block)
    end
  end

  # runs a fast and a busy child with output that cannot be written; returns the busy child's pid
  def run_with_broken_output(stop_grace: 5, &busy)
    pid_reader, pid_writer = IO.pipe
    _ do
      run_forker(%w[fast busy], out: BrokenOutput.new, stop_grace: stop_grace) do |item, io|
        if item == 'busy'
          pid_writer.puts Process.pid
          busy.call
        end
        io.puts item
      end
    end.must_raise Errno::EPIPE
    pid_writer.close
    pid_reader.read.to_i
  end

  def assert_reaped(pid)
    assert_raises(Errno::ECHILD, Errno::ESRCH) { Process.kill(0, pid) && Process.waitpid(pid, Process::WNOHANG) }
  end

  # every "start <item>" line must be followed by that item's lines only, up to its "end <item>" line
  def assert_blocks_contiguous(output, items)
    current = nil
    misplaced = output.each_line.count do |line|
      word, item = line.split
      if word == 'start'
        wrong = !current.nil?
        current = item
      elsif word == 'end'
        wrong = item != current
        current = nil
      else
        wrong = word != current
      end
      wrong
    end

    _(misplaced).must_equal 0
    _(output.scan(/^start (\S+)/).flatten.sort).must_equal items.sort
  end

  it 'runs the block for every item and returns 0 when all succeed' do
    failed = run_forker(%w[a b c]) { |item, io| io.puts "output of #{item}" }

    _(failed).must_equal 0
    _(@out.string.lines.sort).must_equal ["output of a\n", "output of b\n", "output of c\n"]
  end

  it 'returns 0 and prints nothing for an empty list' do
    _(run_forker([]) { |_item, io| io.puts 'never' }).must_equal 0
    _(@out.string).must_equal ''
  end

  it 'runs each block in a child process' do
    run_forker(%w[a]) { |_item, io| io.puts Process.pid }

    _(@out.string.to_i).wont_equal Process.pid
  end

  it 'counts children that exit non-zero or raise' do
    failed = nil
    capture_subprocess_io do
      failed = run_forker(%w[ok exit raise]) do |item, io|
        io.puts item
        exit 1 if item == 'exit'
        raise 'boom' if item == 'raise'
      end
    end

    _(failed).must_equal 2
  end

  it 'still prints what a failing child wrote before failing' do
    failed = nil
    capture_subprocess_io do
      failed = run_forker(%w[a]) do |_item, io|
        io.puts 'partial'
        exit 1
      end
    end

    _(failed).must_equal 1
    _(@out.string).must_equal "partial\n"
  end

  it 'prints a line for each child started when verbose' do
    run_forker(%w[a b], verbose: true) { |_item, _io| nil }

    _(@out.string.lines.sort).must_equal ["Forking a\n", "Forking b\n"]
  end

  it 'does not interleave large outputs from children running in parallel' do
    items = %w[n1 n2 n3 n4]
    run_forker(items, limit: 4) do |item, io|
      io.puts "start #{item}"
      io.write "#{item} #{'x' * 70}\n" * 3000 # ~220 KB, far more than a pipe holds
      io.puts "end #{item}"
    end

    assert_blocks_contiguous @out.string, items
  end

  it 'keeps output intact when it is written in pieces with pauses' do
    items = %w[n1 n2 n3]
    run_forker(items, limit: 3) do |item, io|
      io.puts "start #{item}"
      5.times do
        io.write "#{item} #{'y' * 70}\n" * 300
        io.flush
        sleep 0.05
      end
      io.puts "end #{item}"
    end

    assert_blocks_contiguous @out.string, items
  end

  it 'passes multibyte characters through unchanged when reads split them' do
    text = "é€ü #{'ä' * 50}\n" * 5000 # ~550 KB, read in 64 KB chunks
    run_forker(%w[a]) { |_item, io| io.write text }

    _(@out.string.b).must_equal text.b
  end

  it 'does not hold up other children while one child is slow' do
    run_forker(%w[slow fast1 fast2 fast3], limit: 2) do |item, io|
      if item == 'slow'
        4.times do
          io.write "slow #{'z' * 30_000}\n" # more than a pipe holds in total
          io.flush
          sleep 0.3
        end
      else
        io.puts "#{item} done"
      end
    end

    finished = @out.string.lines.map { |line| line.split.first }.uniq
    _(finished).must_equal %w[fast1 fast2 fast3 slow]
  end

  it 'keeps reading other children while one is slow to exit' do
    report, report_writer = IO.pipe
    started = Time.now
    run_forker(%w[slow_exit busy], limit: 2) do |item, io|
      if item == 'slow_exit'
        at_exit { sleep 1.5 } # e.g. a slow at_exit handler, after the output is complete
        io.puts 'done'
      else
        sleep 0.2
        io.write 'x' * 400_000 # needs the parent to keep reading the pipe
        report_writer.puts Time.now - started
      end
    end
    report_writer.close

    _(report.read.to_f).must_be :<, 1.0
  end

  it 'keeps reading other children while one closes its pipe early and keeps running' do
    report, report_writer = IO.pipe
    started = Time.now
    run_forker(%w[closes_early busy], limit: 2) do |item, io|
      if item == 'closes_early'
        io.puts 'done'
        io.close
        sleep 1.5
      else
        sleep 0.2
        io.write 'x' * 400_000 # needs the parent to keep reading the pipe
        report_writer.puts Time.now - started
      end
    end
    report_writer.close

    _(report.read.to_f).must_be :<, 1.0
  end

  it 'counts a child against the limit until it has exited' do
    report, report_writer = IO.pipe
    started = Time.now
    run_forker(%w[first second], limit: 1) do |item, io|
      report_writer.puts "#{item} #{Time.now - started}"
      io.close
      sleep 0.5 if item == 'first'
    end
    report_writer.close

    _(report.read[/second (\S+)/, 1].to_f).must_be :>=, 0.5
  end

  it 'does not count a child that closes its pipe itself as failed' do
    _(run_forker(%w[a]) { |_item, io| io.close }).must_equal 0
  end

  it 'stops children that are still running when the output cannot be written' do
    started = Time.now
    pid = run_with_broken_output { sleep 30 }

    _(Time.now - started).must_be :<, 5
    assert_reaped pid
  end

  it 'kills children that ignore SIGTERM when the output cannot be written' do
    started = Time.now
    pid = run_with_broken_output(stop_grace: 0.3) do
      trap('TERM', 'IGNORE')
      sleep 30
    end

    _(Time.now - started).must_be :<, 5
    assert_reaped pid
  end

  it 'raises the original error when the output is closed before any child is started' do
    out = IO.pipe[1]
    out.close
    _ { run_forker(%w[a], out: out) { |item, io| io.puts item } }.must_raise IOError
  end

  it 'runs no more than limit children at once' do
    started = Time.now
    run_forker(%w[a b c], limit: 1) { |_item, _io| sleep 0.2 }

    _(Time.now - started).must_be :>=, 0.6
  end

  it 'runs children in parallel up to limit' do
    started = Time.now
    run_forker(%w[a b c], limit: 3) { |_item, _io| sleep 1 }

    _(Time.now - started).must_be :<, 2.5
  end

  it 'treats a limit below 1 as 1' do
    failed = run_forker(%w[a b], limit: 0) { |item, io| io.puts item }

    _(failed).must_equal 0
    _(@out.string.lines.sort).must_equal %W[a\n b\n]
  end
end
