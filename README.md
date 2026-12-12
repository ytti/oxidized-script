# Oxidized Script
CLI and Library to interface with network devices in Oxidized

## Install
 % gem install oxidized-script

## Use

### CLI
```
[fisakytt@lan-login1 ~]% oxs S-2250220 'sh ver'
                Jan 29 2010 12:18:24
                K.14.54
                79
[fisakytt@lan-login1 ~]% cat > cmds
show ip route
[fisakytt@lan-login1 ~]% oxs -x cmds 62.236.123.199
Default gateway is 62.236.123.198

Host               Gateway           Last Use    Total Uses  Interface
ICMP redirect cache is empty
[fisakytt@lan-login1 ~]% cat >> cmds
sh ip cef
[fisakytt@lan-login1 ~]% cat cmds|oxs -x- 62.236.123.199
Default gateway is 62.236.123.198

Host               Gateway           Last Use    Total Uses  Interface
ICMP redirect cache is empty
%IPv4 CEF not running

[nertwork@lan-login2 ~]% oxs --verbose --group ios --threads 4 --regex ^test 'show vrf'
running list for hosts
 - in group: ios
 - (and) matching: ^test
Forking test-node-1
Running commands on test-node-1:
## HOST - test-node-1
## OXS - show vrf
Name                             Default RD          Protocols   Interfaces
  mgmtVRF                          <not set>           ipv4,ipv6   Fa1

[nertwork@lan-login2 ~]% oxs --nodes test-node-1,test-node-2 'show clock'
Running commands on test-node-1:
11:37:10.843 UTC Fri Dec 11 2026
Running commands on test-node-2:
11:37:16.307 UTC Fri Dec 11 2026

[fisakytt@lan-login1 ~]% oxs --help
Usage: oxs [options] hostname [command]
       oxs [options] {-g group | -n nodes | --regex regex | -o ostype} [command]
    -h, --help       show usage
    -m, --model      host model (ios, junos, etc), otherwise discovered from Oxidized source
    -o, --ostype     comma-separated list of models (ios, junos, etc), can be repeated
    -x, --commands   commands file to be sent
    -u, --username   username to use
    -p, --password   password to use
    -t, --timeout    timeout value to use
    -e, --enable     enable password to use
    -c, --community  snmp community to use for discovery
    -g, --group      group to run commands on (ios, junos, etc), specified in oxidized db
    -n, --nodes      comma-separated list of nodes to run commands on, can be repeated
    -r, --threads    specify amount of threads to use for running group
    --regex          run on all hosts that match the regexp
    --dryrun         do a dry run on either groups or regexp to find matching hosts
    --protocols      protocols to use, default "ssh, telnet"
    --no-trim        Dont trim newlines and whitespace when running commands
    -v, --verbose    verbose output, e.g. show commands sent
    -d, --debug      turn on debugging
    --terse          display clean output
    --list-models    list supported models
    --list-nodes     list nodes in oxidized source
[fisakytt@lan-login1 ~]% 


```

The command is a single argument, so quote it if it contains spaces:
`oxs r1 'show version'`. oxs uses only the first argument after the host (or
after the options, when running on several nodes) and ignores the rest, so
`oxs r1 show version` sends just `show`, and `oxs -g core r1 'show version'`
sends `r1` to every node in the group. To send several commands, put them in a
file and use `-x`.

### Multiple usernames and passwords

In Oxidized 1.0.0 or later versions, `username` and `password` in the Oxidized
configuration can be lists. If a device rejects the first username and
password, Oxidized tries the second pair, and so on. This works with SSH and
SCP only.

If you give oxs `-u` or `-p`, it uses only the username and password from the
command line and ignores the lists. If you give only one of the two, oxs takes
the other one from the first pair in the configuration.

For example, with this in the Oxidized configuration:

```yaml
username: [netops, admin]
password: [netops-pw, admin-pw]
```

- `oxs r1 'show version'` logs in as `netops`. If r1 rejects that, it tries
  `admin`.
- `oxs -u backup -p backup-pw r1 'show version'` tries `backup` only.
- `oxs -u admin r1 'show version'` tries `admin` with the password `netops-pw`
  only, which is probably not what you want: give `-p` as well.

### Output to a pipe that closes early

When oxs runs on several nodes (`--group`, `--regex`, `--ostype` or
`--nodes`), it prints each node's output when that node finishes. If you pipe
the output into a command that exits before reading all of it, for example
`oxs -g core 'show run' | head`, oxs stops with a "Broken pipe" error. It also
stops the nodes that are still running, even if they are part of the way
through their commands. Do not pipe the output into such a command when the
commands change the configuration. Write it to a file instead, for example
`oxs -g core 'show run' > out.txt`.

### Library
```
[fisakytt@lan-login1 ~]% cat moi42.b 
#!/usr/bin/env ruby

require 'oxidized/script'

Oxidized::Script.new(:host=>'62.236.123.199') do |oxs|
  puts oxs.cmd 'show mac address-table dynamic vlan 101'
end
[fisakytt@lan-login1 ~]% ./moi42.b 
          Mac Address Table
-------------------------------------------

Vlan    Mac Address       Type        Ports
----    -----------       --------    -----
 101    44d3.ca4c.383e    DYNAMIC     Gi0/1
[fisakytt@lan-login1 ~]% 
```

Oxidized loads its configuration (`~/.config/oxidized/config`, or
`$OXIDIZED_HOME/config`) when it is first used. To load it differently, call
`Oxidized::Config.load` yourself before creating the object.

Oxidized keeps its configuration in one global object, so `:protocols` applies
to the whole process, not just to one `Oxidized::Script` object.
