# xml2resp.jl

A high-fidelity **FDSN StationXML to Legacy SEED RESP** metadata converter implemented in Julia. 

This tool uses Python's `obspy` library via `PyCall` to parse modern StationXML files and converts them into legacy line-oriented ASCII `RESP` files, matching SEED blockette specifications (Blockettes 50, 52, 53, 54, 57, 58, and 61) with character-for-character spacing and precision alignment.

---

## Features

- **High-Fidelity Spacing**: Pads all metadata fields so that values align exactly to column 53 (1-based index) matching standardlegacy SEED formatters.
- **Decorative Boxes**: Centers stage comment boxes dynamically inside a standard 44-character dashed area.
- **Precision Floating-Point Formatting**: Formats zeroes, poles, normalizations, gains, and sensitivities in exact scientific notation with signed exponents (e.g. `3.083990E+05`).
- **Comprehensive Stage Mapping**:
  - **Blockette 50/52**: Station, Network, Location, Channel, Start/End Dates.
  - **Blockette 53**: Poles and Zeros (handles empty pass-through stages and multiple zeros/poles).
  - **Blockette 54**: Coefficients stages (numerator and denominator).
  - **Blockette 57**: Decimation blocks (input rate, factor, offset, delay, correction).
  - **Blockette 58**: Stage gains and overall instrument sensitivity (Stage 0).
  - **Blockette 61**: FIR Response stages (coefficients and symmetry mapping).
- **End Date Thresholding**: Automatically translates standard active channel end dates stamped with the year `2599` to `"No Ending Time"`.
- **Batch Processing**: Supports batch conversion of a folder of StationXML files, generating a separate channel-specific `.resp` file for each component (e.g. `1E.MONTF.HHZ.resp`, `1E.MONTF.HHN.resp`).

---

## Prerequisites

1. **Julia** (v1.9 or higher recommended)
2. **Python** with `obspy` installed in the environment linked to Julia's `PyCall` package.

### Setting Up PyCall and ObsPy
To make sure `PyCall` is configured with the correct Python environment containing `obspy`, run the following in your Julia REPL:

```julia
using Pkg
# 1. Install PyCall if not already installed
Pkg.add("PyCall")

# 2. Configure PyCall to use your local Python environment (e.g., Anaconda or Virtualenv)
ENV["PYTHON"] = "/path/to/your/python/executable"
Pkg.build("PyCall")
```

Verify that `obspy` is importable via PyCall:
```julia
using PyCall
obspy = pyimport("obspy")
println(obspy.__version__)
```

---

## Installation

Clone the repository and change directory:
```bash
git clone https://github.com/yourusername/xml2resp.git
cd xml2resp
```

---

## Usage

### Command Line Interface
You can run the conversion directly from your terminal by specifying the source XML (or directory containing XMLs) and the destination directory:

```bash
# Convert a single StationXML file
julia xml2resp.jl path/to/metadata.xml path/to/output_dir/

# Batch convert all XML files in a directory
julia xml2resp.jl path/to/xml_directory/ path/to/output_dir/
```

### Julia REPL / Scripting Interface
You can also import and run the conversion directly inside your Julia scripts:

```julia
include("xml2resp.jl")

# Run batch conversion
run_conversion("path/to/input.xml", "path/to/output_dir")
```

---

## File Structure

```
xml2resp/
├── README.md          # Project documentation
├── xml2resp.jl        # Main conversion library & command-line interface
└── test_xml2resp.jl   # Line-by-line verification test suite
```

---

## Verification & Testing

A verification test suite is included in `test_xml2resp.jl`. It performs batch conversions on test components and compares them line-by-line against verified reference legacy `RESP` files, reporting any character or column alignment mismatches.

To run the verification suite:
```bash
julia test_xml2resp.jl
```

---

## License

This project is licensed under the MIT License - see the LICENSE file for details.
