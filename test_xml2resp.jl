using Test

include("xml2resp.jl");

function diff_files(ref_path::String, gen_path::String)
    ref_lines = readlines(ref_path)
    gen_lines = readlines(gen_path)
    
    mismatches = 0
    date_differences = 0
    
    max_len = max(length(ref_lines), length(gen_lines))
    for i in 1:max_len
        if i > length(ref_lines)
            println("Line $i: Reference file has ended, but generated file has: [$(gen_lines[i])]")
            mismatches += 1
            continue
        end
        if i > length(gen_lines)
            println("Line $i: Generated file has ended, but reference file has: [$(ref_lines[i])]")
            mismatches += 1
            continue
        end
        
        ref_l = ref_lines[i]
        gen_l = gen_lines[i]
        
        if ref_l != gen_l
            # Allow start date or end date to differ because input XML has different time than reference RESP
            if occursin("Start date:", ref_l) || occursin("End date:", ref_l)
                println("Info: Date line difference at line $i:")
                println("  Ref: [$(ref_l)]")
                println("  Gen: [$(gen_l)]")
                date_differences += 1
            else
                println("Mismatch at line $i:")
                println("  Ref: [$(ref_l)]")
                println("  Gen: [$(gen_l)]")
                # Print character difference details
                for (j, (c1, c2)) in enumerate(zip(ref_l, gen_l))
                    if c1 != c2
                        println("    First char mismatch at char $j: '$c1' vs '$c2'")
                        break
                    end
                end
                mismatches += 1
            end
        end
    end
    
    return mismatches, date_differences
end

function test_conversion()
    xml_dir = "test/1E.MONTF.xml"
    ref_dir = "test/1E.MONTF.resp"
    out_dir = "test/1E.MONTF.xml2resp.resp"
    
    # Run conversion
    println("Running conversion of MONTF XML files...")
    run_conversion(xml_dir, out_dir)
    
    components = ["HHE", "HHN", "HHZ"]
    total_mismatches = 0
    
    for comp in components
        ref_file = joinpath(ref_dir, "1E.MONTF.$(comp).resp")
        gen_file = joinpath(out_dir, "1E.MONTF.$(comp).resp")
        
        println("\nDiffing $(comp) component...")
        mismatches, date_diffs = diff_files(ref_file, gen_file)
        
        if mismatches == 0
            println("SUCCESS: $(comp) component response parameters matched reference exactly (excluding metadata start/end date).")
        else
            println("FAILURE: $(comp) component has $mismatches line mismatches.")
            total_mismatches += mismatches
        end
    end
    
    # Cleanup output dir
    try
        #rm(out_dir; recursive=true, force=true)
    catch e
        # Ignore cleanup errors
    end
    
    @test total_mismatches == 0
end

test_conversion()
