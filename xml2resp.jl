using PyCall
using Printf

# Unit translation mapping
const UNIT_MAP = Dict(
    "M/S" => "M/S - Velocity in Meters Per Second",
    "m/s" => "M/S - Velocity in Meters Per Second",
    "V" => "V - Volts",
    "v" => "V - Volts",
    "COUNTS" => "COUNTS - Digital Counts",
    "counts" => "COUNTS - Digital Counts",
    "COUNT" => "COUNTS - Digital Counts",
    "count" => "COUNTS - Digital Counts"
)

# Poles & Zeros type mapping
const PZ_TYPE_MAP = Dict(
    "LAPLACE (RADIANS/SECOND)" => "A [Laplace Transform (Rad/sec)]",
    "LAPLACE (HERTZ)" => "B [Laplace Transform (Hz)]",
    "DIGITAL (Z-TRANSFORM)" => "D [Digital (Z-transform)]"
)

"""
    get_units(unit_str::AbstractString) -> String

Translate a standard StationXML unit name to its corresponding legacy SEED RESP description.

# Arguments
- `unit_str::AbstractString`: The raw unit name from StationXML (e.g., "m/s", "V", "count").

# Returns
- `String`: The mapped SEED RESP unit description. If no mapping exists, returns the input string converted to uppercase.
"""
function get_units(unit_str::AbstractString)
    return get(UNIT_MAP, unit_str, uppercase(unit_str))
end

"""
    get_pz_type(type_str::AbstractString) -> String

Map a StationXML Poles & Zeros transfer function type string to the legacy SEED RESP equivalent.

# Arguments
- `type_str::AbstractString`: The transfer function type string from StationXML (e.g., "LAPLACE (RADIANS/SECOND)").

# Returns
- `String`: The corresponding SEED RESP transfer function representation. If no mapping exists, returns the input string as-is.
"""
function get_pz_type(type_str::AbstractString)
    return get(PZ_TYPE_MAP, uppercase(type_str), type_str)
end

"""
    format_line(tag::AbstractString, desc::AbstractString, value::Any) -> String

Format a single legacy RESP metadata line with exact column padding.
Values are padded such that they start precisely at index 53 (1-based index).

# Arguments
- `tag::AbstractString`: The blockette field identifier (e.g., "B050F03").
- `desc::AbstractString`: The human-readable description of the field (e.g., "Station").
- `value::Any`: The value to write to the line.

# Returns
- `String`: The formatted, padded line.
"""
function format_line(tag::AbstractString, desc::AbstractString, value::Any)
    prefix = string(tag, "     ", desc, ":")
    pad_len = 52 - length(prefix)
    if pad_len < 0
        pad_len = 0
    end
    padding = " "^pad_len
    return string(prefix, padding, value)
end

"""
    format_box(text::AbstractString) -> String

Generate a standard decorative SEED RESP box comment block.
The input text is centered dynamically inside a dashed comment block of width 44.

# Arguments
- `text::AbstractString`: The comment text to display inside the box.

# Returns
- `String`: The multi-line formatted comment box, ending with a blank comment line prefix (`#        `).
"""
function format_box(text::AbstractString)
    width = 44
    pad_total = width - length(text)
    pad_left = div(pad_total, 2)
    pad_right = pad_total - pad_left
    padded = string(" "^pad_left, text, " "^pad_right)
    
    line1 = "#        +               +--------------------------------------------+                +"
    line2 = string("#        +               |", padded, "|                +")
    line3 = "#        +               +--------------------------------------------+                +"
    return string(line1, "\n", line2, "\n", line3, "\n#        ")
end

"""
    format_doy_date(dt::PyObject) -> String

Convert an ObsPy `UTCDateTime` object to a standard SEED day-of-year (DOY) datetime string.

# Arguments
- `dt::PyObject`: A Python `obspy.core.utcdatetime.UTCDateTime` object.

# Returns
- `String`: The datetime formatted as `YYYY,DOY,HH:MM:SS.f` where `.f` represents tenths of a second.
"""
function format_doy_date(dt::PyObject)
    base_str = dt.strftime("%Y,%j,%H:%M:%S")
    frac = div(dt.microsecond, 100000)
    return string(base_str, ".", frac)
end

"""
    convert_channel(net_code::AbstractString, sta_code::AbstractString, channel::PyObject, out_io::IO)

Convert a single ObsPy Channel response definition to legacy SEED RESP format and write to the output stream.

This function handles the sequential writing of the:
1. Blockette 50/52 Header block (Station, Network, Channel, Location, dates).
2. Blockette 53 Poles & Zeros stages (if any).
3. Blockette 54 Coefficient stages (if any).
4. Blockette 57 Decimation blocks (if present in digital stages).
5. Blockette 58 Gain blocks (per stage).
6. Blockette 58 overall Sensitivity block (Stage 0).

# Arguments
- `net_code::AbstractString`: The network code (e.g., "1E").
- `sta_code::AbstractString`: The station code (e.g., "MONTF").
- `channel::PyObject`: The Python ObsPy Channel object representing the channel metadata.
- `out_io::IO`: The output IO stream (e.g., an open file handle) to write the legacy RESP content.
"""
function convert_channel(net_code::AbstractString, sta_code::AbstractString, channel::PyObject, out_io::IO)
    # 1. Write Header block
    println(out_io, "#        << Nanometrics RESP Writer (centaur-3 v4.9.2)>>")
    println(out_io, "#        ")
    println(out_io, "#        ======== CHANNEL RESPONSE DATA ========")
    println(out_io, format_line("B050F03", "Station", sta_code))
    println(out_io, format_line("B050F16", "Network", net_code))
    
    loc_code = channel.location_code
    if loc_code == "" || isnothing(loc_code)
        loc_code = "??"
    end
    println(out_io, format_line("B052F03", "Location", loc_code))
    println(out_io, format_line("B052F04", "Channel", channel.code))
    
    start_date_str = format_doy_date(channel.start_date)
    println(out_io, format_line("B052F22", "Start date", start_date_str))
    
    end_date_str = "No Ending Time"
    if !isnothing(channel.end_date)
        if channel.end_date.year != 2599
            end_date_str = format_doy_date(channel.end_date)
        end
    end
    println(out_io, format_line("B052F23", "End date", end_date_str))
    println(out_io, "#        =======================================")
    
    # 2. Iterate Response Stages
    resp = channel.response
    if isnothing(resp) || isnothing(resp.response_stages)
        return
    end
    
    for stage in resp.response_stages
        stage_num = stage.stage_sequence_number
        stage_type = pytypeof(stage).__name__
        
        # 2a. Poles & Zeros Stage
        if stage_type == "PolesZerosResponseStage"
            box_text = string("Response (Poles & Zeros),  ", sta_code, " ch ", channel.code)
            println(out_io, format_box(box_text))
            
            pz_type = get_pz_type(stage.pz_transfer_function_type)
            println(out_io, format_line("B053F03", "Transfer function type", pz_type))
            println(out_io, format_line("B053F04", "Stage sequence number", stage_num))
            
            in_units = get_units(stage.input_units)
            println(out_io, format_line("B053F05", "Response in units lookup", in_units))
            
            out_units = get_units(stage.output_units)
            println(out_io, format_line("B053F06", "Response out units lookup", out_units))
            
            norm_factor = @sprintf("%.6E", stage.normalization_factor)
            println(out_io, format_line("B053F07", "A0 normalization factor", norm_factor))
            
            norm_freq = @sprintf("%.6E", stage.normalization_frequency)
            println(out_io, format_line("B053F08", "Normalization frequency", norm_freq))
            
            num_zeros = length(stage.zeros)
            println(out_io, format_line("B053F09", "Number of zeroes", num_zeros))
            
            num_poles = length(stage.poles)
            println(out_io, format_line("B053F14", "Number of poles", num_poles))
            
            if num_zeros > 0
                println(out_io, "#            Complex zeroes:")
                println(out_io, "#             i  real          imag          real_error    imag_error")
                for (z_idx, zero) in enumerate(stage.zeros)
                    real_val = real(zero)
                    imag_val = imag(zero)
                    line = @sprintf("%-10s%5d% 14.6E% 14.6E% 14.6E% 14.6E", "B053F10-13", z_idx - 1, real_val, imag_val, 0.0, 0.0)
                    println(out_io, line)
                end
            end
            
            if num_poles > 0
                println(out_io, "#            Complex poles:")
                println(out_io, "#             i  real          imag          real_error    imag_error")
                for (p_idx, pole) in enumerate(stage.poles)
                    real_val = real(pole)
                    imag_val = imag(pole)
                    line = @sprintf("%-10s%5d% 14.6E% 14.6E% 14.6E% 14.6E", "B053F15-18", p_idx - 1, real_val, imag_val, 0.0, 0.0)
                    println(out_io, line)
                end
            end
            
        # 2b. Coefficients Stage
        elseif stage_type == "CoefficientsTypeResponseStage"
            box_text = string("Response (Coefficients),  ", sta_code, " ch ", channel.code)
            println(out_io, format_box(box_text))
            
            cf_type = stage.cf_transfer_function_type
            if cf_type == "DIGITAL"
                cf_type = "D"
            end
            println(out_io, format_line("B054F03", "Transfer function type", cf_type))
            println(out_io, format_line("B054F04", "Stage sequence number", stage_num))
            
            in_units = get_units(stage.input_units)
            println(out_io, format_line("B054F05", "Response in units lookup", in_units))
            
            out_units = get_units(stage.output_units)
            println(out_io, format_line("B054F06", "Response out units lookup", out_units))
            
            num_numerators = length(stage.numerator)
            println(out_io, format_line("B054F07", "Number of numerators", num_numerators))
            
            num_denominators = length(stage.denominator)
            println(out_io, format_line("B054F10", "Number of denominators", num_denominators))
            
            if num_numerators > 0
                println(out_io, "#            Numerator coefficients:")
                println(out_io, "#             i, coefficient,  error")
                for (n_idx, num) in enumerate(stage.numerator)
                    line = @sprintf("%-10s%5d% 14.6E% 14.6E", "B054F08-09", n_idx - 1, num, 0.0)
                    println(out_io, line)
                end
            end
            
            if num_denominators > 0
                println(out_io, "#            Denominator coefficients:")
                println(out_io, "#             i, coefficient,  error")
                for (d_idx, den) in enumerate(stage.denominator)
                    line = @sprintf("%-10s%5d% 14.6E% 14.6E", "B054F11-12", d_idx - 1, den, 0.0)
                    println(out_io, line)
                end
            end
        elseif stage_type == "FIRResponseStage"
            box_text = string("FIR Response,  ", sta_code, " ch ", channel.code)
            println(out_io, format_box(box_text))
            
            println(out_io, format_line("B061F03", "Stage sequence number", stage_num))
            println(out_io, format_line("B061F04", "Response Name", stage.name))
            
            sym_map = Dict("NONE" => "A", "ODD" => "B", "EVEN" => "C")
            sym_code = get(sym_map, uppercase(stage.symmetry), "A")
            println(out_io, format_line("B061F05", "Symmetry Code", sym_code))
            
            in_units = get_units(stage.input_units)
            println(out_io, format_line("B061F06", "Response in units lookup", in_units))
            
            out_units = get_units(stage.output_units)
            println(out_io, format_line("B061F07", "Response out units lookup", out_units))
            
            num_coeffs = length(stage.coefficients)
            println(out_io, format_line("B061F08", "Number of Coefficients", num_coeffs))
            
            if num_coeffs > 0
                println(out_io, "#              i  FIR Coefficient")
                for (c_idx, coeff) in enumerate(stage.coefficients)
                    line = @sprintf("%-7s%6d  %+12.5E", "B061F09", c_idx - 1, coeff)
                    println(out_io, line)
                end
            end
        end
        
        # 2c. Decimation Block (if decimation info exists)
        if !isnothing(stage.decimation_input_sample_rate)
            box_text = string("Decimation,  ", sta_code, " ch ", channel.code)
            println(out_io, format_box(box_text))
            
            println(out_io, format_line("B057F03", "Stage sequence number", stage_num))
            
            in_rate = @sprintf("%.6E", stage.decimation_input_sample_rate)
            println(out_io, format_line("B057F04", "Input sample rate", in_rate))
            println(out_io, format_line("B057F05", "Decimation factor", stage.decimation_factor))
            println(out_io, format_line("B057F06", "Decimation offset", stage.decimation_offset))
            
            est_delay = @sprintf("%.6E", stage.decimation_delay)
            println(out_io, format_line("B057F07", "Estimated delay (seconds)", est_delay))
            
            corr_applied = @sprintf("%.6E", stage.decimation_correction)
            println(out_io, format_line("B057F08", "Correction applied (seconds)", corr_applied))
        end
        
        # 2d. Gain Block (always follows stage filter)
        box_text = string("Channel Gain,  ", sta_code, " ch ", channel.code)
        println(out_io, format_box(box_text))
        
        println(out_io, format_line("B058F03", "Stage sequence number", stage_num))
        
        gain_val = @sprintf("%.6E", stage.stage_gain)
        println(out_io, format_line("B058F04", "Gain", gain_val))
        
        gain_freq = @sprintf("%.6E HZ", stage.stage_gain_frequency)
        println(out_io, format_line("B058F05", "Frequency of gain", gain_freq))
        println(out_io, format_line("B058F06", "Number of calibrations", 0))
    end
    
    # 3. Overall Sensitivity (Stage 0)
    if !isnothing(resp.instrument_sensitivity)
        sens = resp.instrument_sensitivity
        box_text = string("Channel Sensitivity,  ", sta_code, " ch ", channel.code)
        println(out_io, format_box(box_text))
        
        println(out_io, format_line("B058F03", "Stage sequence number", 0))
        
        sens_val = @sprintf("%.6E", sens.value)
        println(out_io, format_line("B058F04", "Sensitivity", sens_val))
        
        sens_freq = @sprintf("%.6E HZ", sens.frequency)
        println(out_io, format_line("B058F05", "Frequency of sensitivity", sens_freq))
        println(out_io, format_line("B058F06", "Number of calibrations", 0))
    end
end

"""
    run_conversion(xml_source::String, output_dir::String)

Batch convert StationXML metadata files to legacy SEED RESP format.

If the `xml_source` is a directory, the function scans and parses all `.xml` files within it.
If `xml_source` is a single file, only that file is converted.
A separate `.resp` file is generated for each component/channel found inside the parsed metadata
following the naming convention: `[Network].[Station].[Channel].resp`.

# Arguments
- `xml_source::String`: The absolute path to either a single StationXML file or a folder of StationXML files.
- `output_dir::String`: The directory where the parsed legacy RESP files will be written.
"""
function run_conversion(xml_source::String, output_dir::String)
    obspy = pyimport("obspy")
    
    # Check if input is a single file or a directory
    paths_to_process = String[]
    if isdir(xml_source)
        for f in readdir(xml_source)
            if endswith(lowercase(f), ".xml")
                push!(paths_to_process, joinpath(xml_source, f))
            end
        end
    elseif isfile(xml_source)
        push!(paths_to_process, xml_source)
    else
        error("Input StationXML path does not exist: $xml_source")
    end
    
    if isempty(paths_to_process)
        println("No XML files found to process.")
        return
    end
    
    mkpath(output_dir)
    
    for xml_path in paths_to_process
        println("Reading StationXML: ", xml_path)
        try
            inv = obspy.read_inventory(xml_path)
            for net in inv.networks
                for sta in net.stations
                    for cha in sta.channels
                        resp_filename = string(net.code, ".", sta.code, ".", cha.code, ".resp")
                        dest_path = joinpath(output_dir, resp_filename)
                        println("  Writing legacy RESP: ", dest_path)
                        
                        open(dest_path, "w") do io
                            convert_channel(net.code, sta.code, cha, io)
                        end
                    end
                end
            end
        catch e
            println("Error converting $xml_path: ", e)
        end
    end
    println("Conversion complete!")
end

# Command line runner execution if run directly
if abspath(PROGRAM_FILE) == @__FILE__
    if length(ARGS) < 2
        println("Usage: julia xml2resp.jl <input_xml_or_dir> <output_dir>")
        exit(1)
    end
    
    xml_src = ARGS[1]
    out_dir = ARGS[2]
    run_conversion(xml_src, out_dir)
end
