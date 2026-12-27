#!/usr/bin/perl
# #
#   csf-wg: kelola WireGuard di samping CSF (fork CSF-ID)
#   Lihat: csf-wg --help
# #
use strict;
use warnings;
use lib '/usr/local/csf/lib';
use ConfigServer::WgTools;

exit ConfigServer::WgTools::main( @ARGV );
