# lc_shell: convert the SRAM Liberty views of the five analysis corners to .db.
foreach c {SS125 SSM40 TT25 FFM40 FF125} {
    foreach lib $::env(NMA_SRAM_LIB_$c) db $::env(NMA_SRAM_DB_$c) {
        read_lib $lib
        set name [file rootname [file tail $lib]]
        write_lib $name -format db -output $db
        remove_lib -all
        puts "SRAM_DB $c $name"
    }
}
exit
