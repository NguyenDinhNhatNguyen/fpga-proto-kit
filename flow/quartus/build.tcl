# Quartus build, same interface as flow/vivado/build.tcl. Run through the Makefile, or:
#   quartus_sh -t flow/quartus/build.tcl
# Inputs (environment): STEP (check | synth | impl | bit), OUT_DIR, PART (device), FAMILY, TOP, FL_TCL,
#   CONSTRS (space-separated: .sdc files are timing, .tcl files hold set_location_assignment lines),
#   GENERICS (NAME=VALUE ...).
# Quartus writes reports to OUT_DIR: <TOP>.sta.summary is what summary.py reads.

load_package flow

proc env_or {name default} { if {[info exists ::env($name)] && $::env($name) ne ""} { return $::env($name) } ; return $default }
proc need {name} {
    set v [env_or $name ""]
    if {$v eq "" || $v eq "TBD"} { puts "ERROR: $name is not set"; exit 2 }
    return $v
}

set step   [env_or STEP bit]
set out    [need OUT_DIR]
set top    [need TOP]
file mkdir $out
source [need FL_TCL]
foreach d [env_or EXTRA_DEFINES ""] { lappend FL_DEFINES $d }

cd $out
project_new $top -overwrite
set_global_assignment -name FAMILY [need FAMILY]
set_global_assignment -name DEVICE [need PART]
set_global_assignment -name TOP_LEVEL_ENTITY $top
set_global_assignment -name PROJECT_OUTPUT_DIRECTORY .

foreach f $FL_FILES {
    switch -- [string tolower [file extension $f]] {
        .sv   { set_global_assignment -name SYSTEMVERILOG_FILE $f }
        .v    { set_global_assignment -name VERILOG_FILE $f }
        .vhd  - .vhdl { set_global_assignment -name VHDL_FILE $f }
        .qip  { set_global_assignment -name QIP_FILE $f }
        .sdc  { set_global_assignment -name SDC_FILE $f }
        .svh  - .vh { }
        default { puts "WARNING: skipped unknown file type $f" }
    }
}
foreach d $FL_INCDIRS  { set_global_assignment -name SEARCH_PATH $d }
foreach d $FL_DEFINES  { set_global_assignment -name VERILOG_MACRO $d }
foreach g [env_or GENERICS ""] {
    lassign [split $g =] name value
    set_parameter -name $name $value
}
foreach c [env_or CONSTRS ""] {
    switch -- [string tolower [file extension $c]] {
        .sdc { set_global_assignment -name SDC_FILE $c }
        .tcl { source $c }
        default { puts "ERROR: unsupported constraint file $c"; exit 2 }
    }
}
export_assignments

switch -- $step {
    check { execute_module -tool map -args "--analysis_and_elaboration" }
    synth { execute_module -tool map }
    impl  { execute_module -tool map ; execute_module -tool fit ; execute_module -tool sta }
    bit   { execute_flow -compile }
    default { puts "ERROR: unknown STEP $step"; exit 2 }
}
project_close
