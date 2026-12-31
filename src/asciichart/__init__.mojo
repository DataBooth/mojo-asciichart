"""
mojo-asciichart: Nice-looking lightweight console ASCII line charts for Mojo

A native Mojo port of asciichartpy (Python) and asciichart (JavaScript) by Igor Kroitor.

Example:
    ```mojo
    from asciichart import plot
    from std.math import sin, pi

    def main() raises:
        var data = List[Float64]()
        for i in range(120):
            data.append(15.0 * sin(i * ((pi * 4) / 120)))
        print(plot(data))
    ```

License:
    Apache 2.0 - See LICENSE file for details

Acknowledgements:
    - Igor Kroitor: Original asciichart (JS) and asciichartpy (Python)
    - See CREDITS.md for detailed acknowledgements
"""

from std.math import floor, ceil, isnan


@fieldwise_init
struct Color(ImplicitlyCopyable, Copyable, Movable):
    """ANSI color escape codes used by chart rendering."""
    var color: String

    comptime NONE = Color("")
    comptime RED = Color("\033[31m")
    comptime GREEN = Color("\033[32m")
    comptime YELLOW = Color("\033[33m")
    comptime BLUE = Color("\033[34m")
    comptime MAGENTA = Color("\033[35m")
    comptime CYAN = Color("\033[36m")
    comptime END = Color("\033[0m")


@fieldwise_init
struct Symbols(Copyable, Movable):
    """Box-drawing characters for chart rendering."""
    var ZERO_AXIS: String
    var TICK: String
    var GAP_START: String
    var GAP_END: String
    var HORIZONTAL: String
    var CORNER_DOWN_RIGHT: String
    var CORNER_DOWN_LEFT: String
    var CORNER_UP_RIGHT: String
    var CORNER_UP_LEFT: String
    var VERTICAL: String

    def __init__(out self):
        """Create default box-drawing symbols."""
        self.ZERO_AXIS = "┼"
        self.TICK = "┤"
        self.GAP_START = "╶"
        self.GAP_END = "╴"
        self.HORIZONTAL = "─"
        self.CORNER_DOWN_RIGHT = "╰"
        self.CORNER_DOWN_LEFT = "╭"
        self.CORNER_UP_RIGHT = "╮"
        self.CORNER_UP_LEFT = "╯"
        self.VERTICAL = "│"


struct ChartColors(ImplicitlyCopyable, Copyable, Movable):
    """ANSI color scheme for chart elements."""
    var line: Color
    var axis: Color
    var labels: Color

    def __init__(out self, line: Color = Color.NONE, axis: Color = Color.NONE, labels: Color = Color.NONE):
        """Create custom color scheme."""
        self.line = line
        self.axis = axis
        self.labels = labels

    @staticmethod
    def default() -> ChartColors:
        """Default color scheme (no colors)."""
        return ChartColors()

    @staticmethod
    def blue() -> ChartColors:
        """Blue theme - blue line, cyan labels."""
        return ChartColors(line=Color.BLUE, axis=Color.CYAN, labels=Color.CYAN)

    @staticmethod
    def matrix() -> ChartColors:
        """Matrix/terminal theme - green on black."""
        return ChartColors(line=Color.GREEN, axis=Color.GREEN, labels=Color.GREEN)

    @staticmethod
    def fire() -> ChartColors:
        """Fire theme - red/yellow."""
        return ChartColors(line=Color.RED, axis=Color.YELLOW, labels=Color.YELLOW)

    @staticmethod
    def ocean() -> ChartColors:
        """Ocean theme - cyan/blue."""
        return ChartColors(line=Color.CYAN, axis=Color.BLUE, labels=Color.BLUE)

    @staticmethod
    def rainbow() -> ChartColors:
        """Rainbow theme - magenta line."""
        return ChartColors(line=Color.MAGENTA, axis=Color.CYAN, labels=Color.YELLOW)


@fieldwise_init
struct Config(Copyable, Movable):
    """Configuration options for ASCII chart generation."""
    var height: Optional[Int]
    var min_val: Optional[Float64]
    var max_val: Optional[Float64]
    var offset: Int
    var format_str: String
    var colors: Optional[ChartColors]

    def __init__(out self):
        """Create default configuration."""
        self.height = None
        self.min_val = None
        self.max_val = None
        self.offset = 3
        self.format_str = "{:8.2f} "
        self.colors = None


def _isnum(n: Float64) -> Bool:
    """Check if value is a valid number (not NaN)."""
    return not isnan(n)


def _round_half_to_even(value: Float64) -> Int:
    """Implement banker's rounding (IEEE 754): round half to even.

    This matches Python's round() behavior where .5 values round to
    the nearest even integer.

    Examples:
        12.5 -> 12 (round down to even)
        13.5 -> 14 (round up to even)
        20.5 -> 20 (round down to even)
        21.5 -> 22 (round up to even)
    """
    var floored = floor(value)
    var diff = value - floored

    if diff < 0.5:
        return Int(floored)
    elif diff > 0.5:
        return Int(floored) + 1
    else:
        # Exactly 0.5: round to even
        var floor_int = Int(floored)
        return floor_int if floor_int % 2 == 0 else floor_int + 1


def _find_extreme(series: List[Float64], find_max: Bool) raises -> Float64:
    """Find min or max value in series, ignoring NaN.

    Args:
        series: List of Float64 values
        find_max: If True, find maximum; if False, find minimum

    Returns:
        The minimum or maximum value

    Raises:
        Error if no valid numbers found in series
    """
    var result: Optional[Float64] = None
    for i in range(len(series)):
        if _isnum(series[i]):
            if not result:
                result = series[i]
            else:
                var current = result.value()
                if find_max and series[i] > current:
                    result = series[i]
                elif not find_max and series[i] < current:
                    result = series[i]
    if not result:
        raise Error("No valid numbers in series")
    return result.value()


def _min(series: List[Float64]) raises -> Float64:
    """Find minimum value in series, ignoring NaN."""
    return _find_extreme(series, False)


def _max(series: List[Float64]) raises -> Float64:
    """Find maximum value in series, ignoring NaN."""
    return _find_extreme(series, True)


def _validate_series(series: List[Float64]) -> Bool:
    """Check if series has at least one valid (non-NaN) value."""
    for i in range(len(series)):
        if _isnum(series[i]):
            return True
    return False


struct Bounds:
    """Min/max bounds for chart data."""
    var minimum: Float64
    var maximum: Float64

    def __init__(out self, minimum: Float64, maximum: Float64):
        self.minimum = minimum
        self.maximum = maximum


def _get_bounds(series: List[Float64], config: Config) raises -> Bounds:
    """Get min/max bounds from config or calculate from series.

    Args:
        series: List of Float64 values
        config: Configuration with optional min/max overrides

    Returns:
        Bounds with minimum and maximum values

    Raises:
        Error if minimum exceeds maximum
    """
    var minimum = config.min_val.value() if config.min_val else _min(series)
    var maximum = config.max_val.value() if config.max_val else _max(series)

    if minimum > maximum:
        raise Error("The min value cannot exceed the max value.")

    return Bounds(minimum, maximum)


def format_float(value: Float64, width: Int, precision: Int) -> String:
    """Format a Float64 with specified width and precision.

    Mimics Python's format specifier {value:width.precisionf}.
    For example, format_float(12.3456, 8, 2) produces "   12.35" (right-aligned).

    Args:
        value: The float value to format
        width: Total width of the output string (includes sign, digits, and decimal point)
        precision: Number of decimal places

    Returns:
        Formatted string with the value right-aligned in the specified width

    Note:
        This is a workaround for Mojo v0.25.7 which doesn't support format
        specifiers like {:8.2f} in String.format(). Once Mojo's stdlib supports
        this, this function can be replaced.
    """
    # Handle edge cases
    var prec = precision if precision >= 0 else 0

    # Extract integer and fractional parts
    var int_part = Int(value)
    var frac_part = value - Float64(int_part)

    # Handle negative values
    var is_negative = value < 0
    if is_negative:
        int_part = -int_part
        frac_part = -frac_part

    # Convert fractional part to integer with rounding
    var multiplier = 1.0
    for _ in range(prec):
        multiplier *= 10.0
    var frac_int = Int(frac_part * multiplier + 0.5)

    # Handle rounding overflow (e.g., 0.999 with precision=2 -> 1.00)
    if frac_int >= Int(multiplier):
        int_part += 1
        frac_int = 0

    # Build the string: "X.YZ..."
    var result = String(int_part)

    if prec > 0:
        result += "."

        # Pad fractional part to precision digits
        var frac_str = String(frac_int)
        var padding_needed = prec - frac_str.byte_length()
        for _ in range(padding_needed):
            result += "0"
        result += frac_str

    # Add negative sign if needed
    if is_negative:
        var with_sign = "-" + result
        result = with_sign^

    # Right-align in specified width
    while result.byte_length() < width:
        var padded = " " + result
        result = padded^

    return result


def _format_label(value: Float64) -> String:
    """Format label to match Python's '{:8.2f}  ' format.

    Returns a string with 2 decimal places, right-aligned in 8 characters,
    plus two trailing spaces (total 10 chars).
    """
    return format_float(value, 8, 2) + "  "


def _create_grid(rows: Int, width: Int) -> List[List[String]]:
    """Create empty character grid for rendering.

    Args:
        rows: Number of rows in the grid
        width: Number of columns in the grid

    Returns:
        2D grid filled with spaces
    """
    var result = List[List[String]]()
    for _ in range(rows + 1):
        var row = List[String]()
        for _ in range(width):
            row.append(" ")
        result.append(row^)
    return result^


def _draw_axis_and_labels(
    mut result: List[List[String]],
    min2: Int,
    max2: Int,
    offset: Int,
    rows: Int,
    maximum: Float64,
    interval: Float64,
    width: Int,
    symbols: Symbols,
    colors: ChartColors
) -> None:
    """Draw Y-axis labels and tick marks.

    Args:
        result: Grid to draw into (modified in-place)
        min2: Scaled minimum value
        max2: Scaled maximum value
        offset: Left margin offset
        rows: Number of rows
        maximum: Maximum data value
        interval: Data range (max - min)
        width: Grid width
        symbols: Symbol set for rendering
        colors: Color scheme for axis and labels
    """
    for y in range(min2, max2 + 1):
        var row_idx = y - min2
        var label_value = maximum - ((Float64(y - min2) * interval) / Float64(rows)) if rows > 0 else maximum
        var label = _format_label(label_value)

        # Convert label to a list of single-character strings to avoid direct String indexing
        var label_chars = List[String]()
        for slice in label.codepoint_slices():
            label_chars.append(String(slice))

        # Place label (no color applied to individual chars, just to tick)
        var label_len = len(label_chars)
        for i in range(label_len):
            if i < width:
                result[row_idx][i] = label_chars[i]

        # Place tick (with color)
        var tick = symbols.ZERO_AXIS if y == 0 else symbols.TICK
        if String(colors.axis.color) == "":
            result[row_idx][offset - 1] = tick
        else:
            result[row_idx][offset - 1] = String(colors.axis.color) + tick + String(Color.END.color)


def _plot_line_segment(
    mut result: List[List[String]],
    x: Int,
    y0: Int,
    y1: Int,
    rows: Int,
    offset: Int,
    symbols: Symbols,
    line_color: Color
) -> None:
    """Plot a single line segment between two points.

    Args:
        result: Grid to draw into (modified in-place)
        x: X coordinate
        y0: Scaled Y coordinate of first point
        y1: Scaled Y coordinate of second point
        rows: Number of rows
        offset: Left margin offset
        symbols: Symbol set for rendering
        line_color: Color for the line
    """
    def colored(symbol: String, line_color: Color) -> String:
        # Only apply color if not NONE
        if String(line_color.color) == "":
            return symbol
        return String(line_color.color) + symbol + String(Color.END.color)

    if y0 == y1:
        result[rows - y0][x + offset] = colored(symbols.HORIZONTAL, line_color)
        return

    # Draw corners
    if y0 > y1:  # Ascending
        result[rows - y1][x + offset] = colored(symbols.CORNER_DOWN_RIGHT, line_color)
        result[rows - y0][x + offset] = colored(symbols.CORNER_UP_RIGHT, line_color)
    else:  # Descending
        result[rows - y1][x + offset] = colored(symbols.CORNER_DOWN_LEFT, line_color)
        result[rows - y0][x + offset] = colored(symbols.CORNER_UP_LEFT, line_color)

    # Fill vertical connector
    for y in range(min(y0, y1) + 1, max(y0, y1)):
        result[rows - y][x + offset] = colored(symbols.VERTICAL, line_color)


def plot(series: List[Float64]) raises -> String:
    """Generate an ASCII line chart with default configuration."""
    return plot(series, Config())


def plot(series: List[Float64], config: Config) raises -> String:
    """
    Generate an ASCII line chart from a list of Float64 values.

    Args:
        series: List of Float64 values to plot.
        config: Optional configuration for chart appearance.

    Returns:
        String containing the ASCII chart.

    Example:
        ```mojo
        var data = List[Float64]()
        for i in range(10):
            data.append(Float64(i))
        print(plot(data))
        ```
    """
    # Handle empty series or all-NaN series
    if len(series) == 0 or not _validate_series(series):
        return ""

    # Get min/max bounds
    var bounds = _get_bounds(series, config)
    var minimum = bounds.minimum
    var maximum = bounds.maximum

    # Create symbols for rendering
    var symbols = Symbols()

    # Get colors (default to no colors)
    var colors = config.colors.value() if config.colors else ChartColors.default()

    # Calculate dimensions
    var interval = maximum - minimum
    # Offset needs to accommodate the label width (10 chars: 8 for number + 2 spaces)
    # plus 1 for the tick mark itself
    var label_width = 10  # Length of formatted label with 2 trailing spaces
    var offset = max(config.offset, label_width + 1)  # Label (0-9) + tick (10) + data starts at 11
    var height: Float64
    if config.height:
        height = Float64(config.height.value())
    else:
        height = interval

    var ratio: Float64
    if interval > 0:
        ratio = height / interval
    else:
        ratio = 1.0

    var min2 = Int(floor(minimum * ratio))
    var max2 = Int(ceil(maximum * ratio))
    var rows = max2 - min2
    var width = len(series) + offset

    # Helper functions for scaling
    def clamp(n: Float64, minimum: Float64, maximum: Float64) -> Float64:
        if n < minimum:
            return minimum
        elif n > maximum:
            return maximum
        else:
            return n
    def scaled(y: Float64, minimum: Float64, maximum: Float64, ratio: Float64, min2: Int) -> Int:
        var scaled_val = clamp(y, minimum, maximum) * ratio
        return _round_half_to_even(scaled_val) - min2

    # Create result grid
    var result = _create_grid(rows, width)

    # Draw axis and labels
    _draw_axis_and_labels(result, min2, max2, offset, rows, maximum, interval, width, symbols, colors)

    # Plot first value
    var d0 = series[0]
    if _isnum(d0):
        var tick = symbols.ZERO_AXIS
        if String(colors.axis.color) == "":
            result[rows - scaled(d0, minimum, maximum, ratio, min2)][offset - 1] = tick
        else:
            result[rows - scaled(d0, minimum, maximum, ratio, min2)][offset - 1] = String(colors.axis.color) + tick + String(Color.END.color)

    # Plot the line
    for x in range(len(series) - 1):
        var v0 = series[x]
        var v1 = series[x + 1]

        # Handle NaN cases
        if isnan(v0) and isnan(v1):
            continue

        if isnan(v0) and _isnum(v1):
            var gap_start: String
            if String(colors.line.color) == "":
                gap_start = symbols.GAP_START
            else:
                gap_start = String(colors.line.color) + symbols.GAP_START + String(Color.END.color)
            result[rows - scaled(v1, minimum, maximum, ratio, min2)][x + offset] = gap_start
            continue

        if _isnum(v0) and isnan(v1):
            var gap_end: String
            if String(colors.line.color) == "":
                gap_end = symbols.GAP_END
            else:
                gap_end = String(colors.line.color) + symbols.GAP_END + String(Color.END.color)
            result[rows - scaled(v0, minimum, maximum, ratio, min2)][x + offset] = gap_end
            continue

        # Both values are valid numbers - use helper function
        var y0 = scaled(v0, minimum, maximum, ratio, min2)
        var y1 = scaled(v1, minimum, maximum, ratio, min2)
        _plot_line_segment(result, x, y0, y1, rows, offset, symbols, colors.line)

    # Join result into string
    var output = String("")
    for i in range(len(result)):
        var line = String("")
        for j in range(len(result[i])):
            line += result[i][j]
        # Right-strip the line
        var stripped = line.rstrip()
        output += stripped
        if i < len(result) - 1:
            output += "\n"

    return output
