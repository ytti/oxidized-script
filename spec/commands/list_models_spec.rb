require_relative '../spec_helper'
require 'oxidized/script/commands/list-models'

describe Oxidized::Script::Command::ListModels do
  it 'lists the models shipped with Oxidized' do
    out, = capture_io { Oxidized::Script::Command::ListModels.run }

    _(out).must_match(/^\s+ios - .*ios\.rb$/)
    _(out).must_match(/^\s+junos - .*junos\.rb$/)
  end
end
