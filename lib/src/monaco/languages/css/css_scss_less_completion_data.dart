// GENERATED FILE — do not edit by hand.
//
// SCSS/LESS completion tables of vscode-css-languageservice@6.2.14
// (from monaco-editor 0.57.0 node_modules), extracted from:
//   * services/scssCompletion.js  SCSSCompletion.builtInFuncs,
//     colorProposals, selectorFuncs, variableDefaults, scssAtDirectives,
//     scssModuleLoaders, scssModuleBuiltIns;
//   * services/lessCompletion.js  LESSCompletion.builtInProposals,
//     colorProposals.
// Regenerate with
//   node test/monaco/languages/css/tools/generate_css_scss_less_data.mjs
//
// Module documentation has upstream `addReferencesToDocumentation`
// pre-applied (markdown + blank line + `[Sass documentation](url)`).

/// One SCSS function proposal: raw upstream `func` signature, plain-string
/// documentation (`desc`) and the optional restriction `type` used to filter
/// term proposals against a property entry's restrictions.
class CssScssFunctionProposal {
  const CssScssFunctionProposal({
    required this.func,
    this.description,
    this.type,
  });

  final String func;
  final String? description;
  final String? type;
}

/// One LESS function proposal (upstream `{name, example, description, type?}`).
class CssLessFunctionProposal {
  const CssLessFunctionProposal({
    required this.name,
    this.example,
    this.description,
    this.type,
  });

  final String name;
  final String? example;
  final String? description;
  final String? type;
}

/// One SCSS at-directive completion (`scssAtDirectives`): plain-string
/// documentation, no textEdit upstream, optional snippet insertText.
class CssScssAtDirective {
  const CssScssAtDirective({
    required this.label,
    required this.documentation,
    this.insertText,
    this.isSnippet = false,
  });

  final String label;
  final String documentation;
  final String? insertText;
  final bool isSnippet;
}

/// One SCSS module completion (`scssModuleLoaders` / `scssModuleBuiltIns`):
/// markdown documentation already merged with its references, optional
/// snippet insertText (`@use $0;` / `@forward $0;`).
class CssScssModule {
  const CssScssModule({
    required this.label,
    required this.documentation,
    this.insertText,
    this.isSnippet = false,
  });

  final String label;
  final String documentation;
  final String? insertText;
  final bool isSnippet;
}

/// SCSS `getTermProposals` built-in functions in upstream order.
const List<CssScssFunctionProposal> cssScssBuiltInFunctions = <CssScssFunctionProposal>[
  CssScssFunctionProposal(func: "unquote(\$string)", description: "Removes quotes from a string."),
  CssScssFunctionProposal(func: "quote(\$string)", description: "Adds quotes to a string."),
  CssScssFunctionProposal(func: "str-length(\$string)", description: "Returns the number of characters in a string."),
  CssScssFunctionProposal(func: "str-insert(\$string, \$insert, \$index)", description: "Inserts \$insert into \$string at \$index."),
  CssScssFunctionProposal(func: "str-index(\$string, \$substring)", description: "Returns the index of the first occurance of \$substring in \$string."),
  CssScssFunctionProposal(func: "str-slice(\$string, \$start-at, [\$end-at])", description: "Extracts a substring from \$string."),
  CssScssFunctionProposal(func: "to-upper-case(\$string)", description: "Converts a string to upper case."),
  CssScssFunctionProposal(func: "to-lower-case(\$string)", description: "Converts a string to lower case."),
  CssScssFunctionProposal(func: "percentage(\$number)", description: "Converts a unitless number to a percentage.", type: "percentage"),
  CssScssFunctionProposal(func: "round(\$number)", description: "Rounds a number to the nearest whole number."),
  CssScssFunctionProposal(func: "ceil(\$number)", description: "Rounds a number up to the next whole number."),
  CssScssFunctionProposal(func: "floor(\$number)", description: "Rounds a number down to the previous whole number."),
  CssScssFunctionProposal(func: "abs(\$number)", description: "Returns the absolute value of a number."),
  CssScssFunctionProposal(func: "min(\$numbers)", description: "Finds the minimum of several numbers."),
  CssScssFunctionProposal(func: "max(\$numbers)", description: "Finds the maximum of several numbers."),
  CssScssFunctionProposal(func: "random([\$limit])", description: "Returns a random number."),
  CssScssFunctionProposal(func: "length(\$list)", description: "Returns the length of a list."),
  CssScssFunctionProposal(func: "nth(\$list, \$n)", description: "Returns a specific item in a list."),
  CssScssFunctionProposal(func: "set-nth(\$list, \$n, \$value)", description: "Replaces the nth item in a list."),
  CssScssFunctionProposal(func: "join(\$list1, \$list2, [\$separator])", description: "Joins together two lists into one."),
  CssScssFunctionProposal(func: "append(\$list1, \$val, [\$separator])", description: "Appends a single value onto the end of a list."),
  CssScssFunctionProposal(func: "zip(\$lists)", description: "Combines several lists into a single multidimensional list."),
  CssScssFunctionProposal(func: "index(\$list, \$value)", description: "Returns the position of a value within a list."),
  CssScssFunctionProposal(func: "list-separator(#list)", description: "Returns the separator of a list."),
  CssScssFunctionProposal(func: "map-get(\$map, \$key)", description: "Returns the value in a map associated with a given key."),
  CssScssFunctionProposal(func: "map-merge(\$map1, \$map2)", description: "Merges two maps together into a new map."),
  CssScssFunctionProposal(func: "map-remove(\$map, \$keys)", description: "Returns a new map with keys removed."),
  CssScssFunctionProposal(func: "map-keys(\$map)", description: "Returns a list of all keys in a map."),
  CssScssFunctionProposal(func: "map-values(\$map)", description: "Returns a list of all values in a map."),
  CssScssFunctionProposal(func: "map-has-key(\$map, \$key)", description: "Returns whether a map has a value associated with a given key."),
  CssScssFunctionProposal(func: "keywords(\$args)", description: "Returns the keywords passed to a function that takes variable arguments."),
  CssScssFunctionProposal(func: "feature-exists(\$feature)", description: "Returns whether a feature exists in the current Sass runtime."),
  CssScssFunctionProposal(func: "variable-exists(\$name)", description: "Returns whether a variable with the given name exists in the current scope."),
  CssScssFunctionProposal(func: "global-variable-exists(\$name)", description: "Returns whether a variable with the given name exists in the global scope."),
  CssScssFunctionProposal(func: "function-exists(\$name)", description: "Returns whether a function with the given name exists."),
  CssScssFunctionProposal(func: "mixin-exists(\$name)", description: "Returns whether a mixin with the given name exists."),
  CssScssFunctionProposal(func: "inspect(\$value)", description: "Returns the string representation of a value as it would be represented in Sass."),
  CssScssFunctionProposal(func: "type-of(\$value)", description: "Returns the type of a value."),
  CssScssFunctionProposal(func: "unit(\$number)", description: "Returns the unit(s) associated with a number."),
  CssScssFunctionProposal(func: "unitless(\$number)", description: "Returns whether a number has units."),
  CssScssFunctionProposal(func: "comparable(\$number1, \$number2)", description: "Returns whether two numbers can be added, subtracted, or compared."),
  CssScssFunctionProposal(func: "call(\$name, \$args…)", description: "Dynamically calls a Sass function."),
];

/// SCSS `getColorProposals` color functions (prepended to the base CSS color
/// proposals when the property has a `color` restriction).
const List<CssScssFunctionProposal> cssScssColorProposals = <CssScssFunctionProposal>[
  CssScssFunctionProposal(func: "red(\$color)", description: "Gets the red component of a color."),
  CssScssFunctionProposal(func: "green(\$color)", description: "Gets the green component of a color."),
  CssScssFunctionProposal(func: "blue(\$color)", description: "Gets the blue component of a color."),
  CssScssFunctionProposal(func: "mix(\$color, \$color, [\$weight])", description: "Mixes two colors together."),
  CssScssFunctionProposal(func: "hue(\$color)", description: "Gets the hue component of a color."),
  CssScssFunctionProposal(func: "saturation(\$color)", description: "Gets the saturation component of a color."),
  CssScssFunctionProposal(func: "lightness(\$color)", description: "Gets the lightness component of a color."),
  CssScssFunctionProposal(func: "adjust-hue(\$color, \$degrees)", description: "Changes the hue of a color."),
  CssScssFunctionProposal(func: "lighten(\$color, \$amount)", description: "Makes a color lighter."),
  CssScssFunctionProposal(func: "darken(\$color, \$amount)", description: "Makes a color darker."),
  CssScssFunctionProposal(func: "saturate(\$color, \$amount)", description: "Makes a color more saturated."),
  CssScssFunctionProposal(func: "desaturate(\$color, \$amount)", description: "Makes a color less saturated."),
  CssScssFunctionProposal(func: "grayscale(\$color)", description: "Converts a color to grayscale."),
  CssScssFunctionProposal(func: "complement(\$color)", description: "Returns the complement of a color."),
  CssScssFunctionProposal(func: "invert(\$color)", description: "Returns the inverse of a color."),
  CssScssFunctionProposal(func: "alpha(\$color)", description: "Gets the opacity component of a color."),
  CssScssFunctionProposal(func: "opacity(\$color)", description: "Gets the alpha component (opacity) of a color."),
  CssScssFunctionProposal(func: "rgba(\$color, \$alpha)", description: "Changes the alpha component for a color."),
  CssScssFunctionProposal(func: "opacify(\$color, \$amount)", description: "Makes a color more opaque."),
  CssScssFunctionProposal(func: "fade-in(\$color, \$amount)", description: "Makes a color more opaque."),
  CssScssFunctionProposal(func: "transparentize(\$color, \$amount)", description: "Makes a color more transparent."),
  CssScssFunctionProposal(func: "fade-out(\$color, \$amount)", description: "Makes a color more transparent."),
  CssScssFunctionProposal(func: "adjust-color(\$color, [\$red], [\$green], [\$blue], [\$hue], [\$saturation], [\$lightness], [\$alpha])", description: "Increases or decreases one or more components of a color."),
  CssScssFunctionProposal(func: "scale-color(\$color, [\$red], [\$green], [\$blue], [\$saturation], [\$lightness], [\$alpha])", description: "Fluidly scales one or more properties of a color."),
  CssScssFunctionProposal(func: "change-color(\$color, [\$red], [\$green], [\$blue], [\$hue], [\$saturation], [\$lightness], [\$alpha])", description: "Changes one or more properties of a color."),
  CssScssFunctionProposal(func: "ie-hex-str(\$color)", description: "Converts a color into the format understood by IE filters."),
];

/// SCSS `getCompletionsForSelector` selector functions (sortText `z`).
const List<CssScssFunctionProposal> cssScssSelectorFunctions = <CssScssFunctionProposal>[
  CssScssFunctionProposal(func: "selector-nest(\$selectors…)", description: "Nests selector beneath one another like they would be nested in the stylesheet."),
  CssScssFunctionProposal(func: "selector-append(\$selectors…)", description: "Appends selectors to one another without spaces in between."),
  CssScssFunctionProposal(func: "selector-extend(\$selector, \$extendee, \$extender)", description: "Extends \$extendee with \$extender within \$selector."),
  CssScssFunctionProposal(func: "selector-replace(\$selector, \$original, \$replacement)", description: "Replaces \$original with \$replacement within \$selector."),
  CssScssFunctionProposal(func: "selector-unify(\$selector1, \$selector2)", description: "Unifies two selectors to produce a selector that matches elements matched by both."),
  CssScssFunctionProposal(func: "is-superselector(\$super, \$sub)", description: "Returns whether \$super matches all the elements \$sub does, and possibly more."),
  CssScssFunctionProposal(func: "simple-selectors(\$selector)", description: "Returns the simple selectors that comprise a compound selector."),
  CssScssFunctionProposal(func: "selector-parse(\$selector)", description: "Parses a selector into the format returned by &."),
];

/// SCSS `scssAtDirectives` (`getCompletionsForDeclarationProperty` and
/// `getCompletionForTopLevel`).
const List<CssScssAtDirective> cssScssAtDirectives = <CssScssAtDirective>[
  CssScssAtDirective(label: "@extend", documentation: "Inherits the styles of another selector."),
  CssScssAtDirective(label: "@at-root", documentation: "Causes one or more rules to be emitted at the root of the document."),
  CssScssAtDirective(label: "@debug", documentation: "Prints the value of an expression to the standard error output stream. Useful for debugging complicated Sass files."),
  CssScssAtDirective(label: "@warn", documentation: "Prints the value of an expression to the standard error output stream. Useful for libraries that need to warn users of deprecations or recovering from minor mixin usage mistakes. Warnings can be turned off with the `--quiet` command-line option or the `:quiet` Sass option."),
  CssScssAtDirective(label: "@error", documentation: "Throws the value of an expression as a fatal error with stack trace. Useful for validating arguments to mixins and functions."),
  CssScssAtDirective(label: "@if", documentation: "Includes the body if the expression does not evaluate to `false` or `null`.", insertText: "@if \${1:expr} {\n\t\$0\n}", isSnippet: true),
  CssScssAtDirective(label: "@for", documentation: "For loop that repeatedly outputs a set of styles for each `\$var` in the `from/through` or `from/to` clause.", insertText: "@for \\\$\${1:var} from \${2:start} \${3|to,through|} \${4:end} {\n\t\$0\n}", isSnippet: true),
  CssScssAtDirective(label: "@each", documentation: "Each loop that sets `\$var` to each item in the list or map, then outputs the styles it contains using that value of `\$var`.", insertText: "@each \\\$\${1:var} in \${2:list} {\n\t\$0\n}", isSnippet: true),
  CssScssAtDirective(label: "@while", documentation: "While loop that takes an expression and repeatedly outputs the nested styles until the statement evaluates to `false`.", insertText: "@while \${1:condition} {\n\t\$0\n}", isSnippet: true),
  CssScssAtDirective(label: "@mixin", documentation: "Defines styles that can be re-used throughout the stylesheet with `@include`.", insertText: "@mixin \${1:name} {\n\t\$0\n}", isSnippet: true),
  CssScssAtDirective(label: "@include", documentation: "Includes the styles defined by another mixin into the current rule."),
  CssScssAtDirective(label: "@function", documentation: "Defines complex operations that can be re-used throughout stylesheets."),
];

/// SCSS `scssModuleLoaders` (`getCompletionForTopLevel`).
const List<CssScssModule> cssScssModuleLoaders = <CssScssModule>[
  CssScssModule(label: "@use", documentation: "Loads mixins, functions, and variables from other Sass stylesheets as 'modules', and combines CSS from multiple stylesheets together.\n\n[Sass documentation](https://sass-lang.com/documentation/at-rules/use)", insertText: "@use \$0;", isSnippet: true),
  CssScssModule(label: "@forward", documentation: "Loads a Sass stylesheet and makes its mixins, functions, and variables available when this stylesheet is loaded with the @use rule.\n\n[Sass documentation](https://sass-lang.com/documentation/at-rules/forward)", insertText: "@forward \$0;", isSnippet: true),
];

/// SCSS `scssModuleBuiltIns` (`getCompletionForImportPath` for `@use` /
/// `@forward` string literals).
const List<CssScssModule> cssScssModuleBuiltIns = <CssScssModule>[
  CssScssModule(label: "sass:math", documentation: "Provides functions that operate on numbers.\n\n[Sass documentation](https://sass-lang.com/documentation/modules/math)"),
  CssScssModule(label: "sass:string", documentation: "Makes it easy to combine, search, or split apart strings.\n\n[Sass documentation](https://sass-lang.com/documentation/modules/string)"),
  CssScssModule(label: "sass:color", documentation: "Generates new colors based on existing ones, making it easy to build color themes.\n\n[Sass documentation](https://sass-lang.com/documentation/modules/color)"),
  CssScssModule(label: "sass:list", documentation: "Lets you access and modify values in lists.\n\n[Sass documentation](https://sass-lang.com/documentation/modules/list)"),
  CssScssModule(label: "sass:map", documentation: "Makes it possible to look up the value associated with a key in a map, and much more.\n\n[Sass documentation](https://sass-lang.com/documentation/modules/map)"),
  CssScssModule(label: "sass:selector", documentation: "Provides access to Sass’s powerful selector engine.\n\n[Sass documentation](https://sass-lang.com/documentation/modules/selector)"),
  CssScssModule(label: "sass:meta", documentation: "Exposes the details of Sass’s inner workings.\n\n[Sass documentation](https://sass-lang.com/documentation/modules/meta)"),
];

/// SCSS `SCSSCompletion.variableDefaults` used by `createReplaceFunction`
/// to fill snippet tab stops for `$name` parameters.
const Map<String, String> cssScssVariableDefaults = <String, String>{
  "\$red": "1",
  "\$green": "2",
  "\$blue": "3",
  "\$alpha": "1.0",
  "\$color": "#000000",
  "\$weight": "0.5",
  "\$hue": "0",
  "\$saturation": "0%",
  "\$lightness": "0%",
  "\$degrees": "0",
  "\$amount": "0",
  "\$string": "\"\"",
  "\$substring": "\"s\"",
  "\$number": "0",
  "\$limit": "1",
};

/// LESS `getTermProposals` built-in functions in upstream order.
const List<CssLessFunctionProposal> cssLessBuiltInFunctions = <CssLessFunctionProposal>[
  CssLessFunctionProposal(name: "if", example: "if(condition, trueValue [, falseValue]);", description: "returns one of two values depending on a condition."),
  CssLessFunctionProposal(name: "boolean", example: "boolean(condition);", description: "\"store\" a boolean test for later evaluation in a guard or if()."),
  CssLessFunctionProposal(name: "length", example: "length(@list);", description: "returns the number of elements in a value list"),
  CssLessFunctionProposal(name: "extract", example: "extract(@list, index);", description: "returns a value at the specified position in the list"),
  CssLessFunctionProposal(name: "range", example: "range([start, ] end [, step]);", description: "generate a list spanning a range of values"),
  CssLessFunctionProposal(name: "each", example: "each(@list, ruleset);", description: "bind the evaluation of a ruleset to each member of a list."),
  CssLessFunctionProposal(name: "escape", example: "escape(@string);", description: "URL encodes a string"),
  CssLessFunctionProposal(name: "e", example: "e(@string);", description: "escape string content"),
  CssLessFunctionProposal(name: "replace", example: "replace(@string, @pattern, @replacement[, @flags]);", description: "string replace"),
  CssLessFunctionProposal(name: "unit", example: "unit(@dimension, [@unit: '']);", description: "remove or change the unit of a dimension"),
  CssLessFunctionProposal(name: "color", example: "color(@string);", description: "parses a string to a color", type: "color"),
  CssLessFunctionProposal(name: "convert", example: "convert(@value, unit);", description: "converts numbers from one type into another"),
  CssLessFunctionProposal(name: "data-uri", example: "data-uri([mimetype,] url);", description: "inlines a resource and falls back to `url()`", type: "url"),
  CssLessFunctionProposal(name: "abs", example: "abs(number);", description: "absolute value of a number"),
  CssLessFunctionProposal(name: "acos", example: "acos(number);", description: "arccosine - inverse of cosine function"),
  CssLessFunctionProposal(name: "asin", example: "asin(number);", description: "arcsine - inverse of sine function"),
  CssLessFunctionProposal(name: "ceil", example: "ceil(@number);", description: "rounds up to an integer"),
  CssLessFunctionProposal(name: "cos", example: "cos(number);", description: "cosine function"),
  CssLessFunctionProposal(name: "floor", example: "floor(@number);", description: "rounds down to an integer"),
  CssLessFunctionProposal(name: "percentage", example: "percentage(@number);", description: "converts to a %, e.g. 0.5 > 50%", type: "percentage"),
  CssLessFunctionProposal(name: "round", example: "round(number, [places: 0]);", description: "rounds a number to a number of places"),
  CssLessFunctionProposal(name: "sqrt", example: "sqrt(number);", description: "calculates square root of a number"),
  CssLessFunctionProposal(name: "sin", example: "sin(number);", description: "sine function"),
  CssLessFunctionProposal(name: "tan", example: "tan(number);", description: "tangent function"),
  CssLessFunctionProposal(name: "atan", example: "atan(number);", description: "arctangent - inverse of tangent function"),
  CssLessFunctionProposal(name: "pi", example: "pi();", description: "returns pi"),
  CssLessFunctionProposal(name: "pow", example: "pow(@base, @exponent);", description: "first argument raised to the power of the second argument"),
  CssLessFunctionProposal(name: "mod", example: "mod(number, number);", description: "first argument modulus second argument"),
  CssLessFunctionProposal(name: "min", example: "min(@x, @y);", description: "returns the lowest of one or more values"),
  CssLessFunctionProposal(name: "max", example: "max(@x, @y);", description: "returns the lowest of one or more values"),
];

/// LESS `getColorProposals` color functions (prepended to the base CSS color
/// proposals when the property has a `color` restriction).
const List<CssLessFunctionProposal> cssLessColorProposals = <CssLessFunctionProposal>[
  CssLessFunctionProposal(name: "argb", example: "argb(@color);", description: "creates a #AARRGGBB"),
  CssLessFunctionProposal(name: "hsl", example: "hsl(@hue, @saturation, @lightness);", description: "creates a color"),
  CssLessFunctionProposal(name: "hsla", example: "hsla(@hue, @saturation, @lightness, @alpha);", description: "creates a color"),
  CssLessFunctionProposal(name: "hsv", example: "hsv(@hue, @saturation, @value);", description: "creates a color"),
  CssLessFunctionProposal(name: "hsva", example: "hsva(@hue, @saturation, @value, @alpha);", description: "creates a color"),
  CssLessFunctionProposal(name: "hue", example: "hue(@color);", description: "returns the `hue` channel of `@color` in the HSL space"),
  CssLessFunctionProposal(name: "saturation", example: "saturation(@color);", description: "returns the `saturation` channel of `@color` in the HSL space"),
  CssLessFunctionProposal(name: "lightness", example: "lightness(@color);", description: "returns the `lightness` channel of `@color` in the HSL space"),
  CssLessFunctionProposal(name: "hsvhue", example: "hsvhue(@color);", description: "returns the `hue` channel of `@color` in the HSV space"),
  CssLessFunctionProposal(name: "hsvsaturation", example: "hsvsaturation(@color);", description: "returns the `saturation` channel of `@color` in the HSV space"),
  CssLessFunctionProposal(name: "hsvvalue", example: "hsvvalue(@color);", description: "returns the `value` channel of `@color` in the HSV space"),
  CssLessFunctionProposal(name: "red", example: "red(@color);", description: "returns the `red` channel of `@color`"),
  CssLessFunctionProposal(name: "green", example: "green(@color);", description: "returns the `green` channel of `@color`"),
  CssLessFunctionProposal(name: "blue", example: "blue(@color);", description: "returns the `blue` channel of `@color`"),
  CssLessFunctionProposal(name: "alpha", example: "alpha(@color);", description: "returns the `alpha` channel of `@color`"),
  CssLessFunctionProposal(name: "luma", example: "luma(@color);", description: "returns the `luma` value (perceptual brightness) of `@color`"),
  CssLessFunctionProposal(name: "saturate", example: "saturate(@color, 10%);", description: "return `@color` 10% points more saturated"),
  CssLessFunctionProposal(name: "desaturate", example: "desaturate(@color, 10%);", description: "return `@color` 10% points less saturated"),
  CssLessFunctionProposal(name: "lighten", example: "lighten(@color, 10%);", description: "return `@color` 10% points lighter"),
  CssLessFunctionProposal(name: "darken", example: "darken(@color, 10%);", description: "return `@color` 10% points darker"),
  CssLessFunctionProposal(name: "fadein", example: "fadein(@color, 10%);", description: "return `@color` 10% points less transparent"),
  CssLessFunctionProposal(name: "fadeout", example: "fadeout(@color, 10%);", description: "return `@color` 10% points more transparent"),
  CssLessFunctionProposal(name: "fade", example: "fade(@color, 50%);", description: "return `@color` with 50% transparency"),
  CssLessFunctionProposal(name: "spin", example: "spin(@color, 10);", description: "return `@color` with a 10 degree larger in hue"),
  CssLessFunctionProposal(name: "mix", example: "mix(@color1, @color2, [@weight: 50%]);", description: "return a mix of `@color1` and `@color2`"),
  CssLessFunctionProposal(name: "greyscale", example: "greyscale(@color);", description: "returns a grey, 100% desaturated color"),
  CssLessFunctionProposal(name: "contrast", example: "contrast(@color1, [@darkcolor: black], [@lightcolor: white], [@threshold: 43%]);", description: "return `@darkcolor` if `@color1 is> 43% luma` otherwise return `@lightcolor`, see notes"),
  CssLessFunctionProposal(name: "multiply", example: "multiply(@color1, @color2);"),
  CssLessFunctionProposal(name: "screen", example: "screen(@color1, @color2);"),
  CssLessFunctionProposal(name: "overlay", example: "overlay(@color1, @color2);"),
  CssLessFunctionProposal(name: "softlight", example: "softlight(@color1, @color2);"),
  CssLessFunctionProposal(name: "hardlight", example: "hardlight(@color1, @color2);"),
  CssLessFunctionProposal(name: "difference", example: "difference(@color1, @color2);"),
  CssLessFunctionProposal(name: "exclusion", example: "exclusion(@color1, @color2);"),
  CssLessFunctionProposal(name: "average", example: "average(@color1, @color2);"),
  CssLessFunctionProposal(name: "negation", example: "negation(@color1, @color2);"),
];
