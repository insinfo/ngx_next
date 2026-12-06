// Generated from esbuild v0.28.2 `internal/css_ast/css_decl_table.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

/// Known declaration kinds (esbuild `css_ast.D`).
abstract final class D {
  static const int unknown = 0;
  static const int alignContent = 1;
  static const int alignItems = 2;
  static const int alignSelf = 3;
  static const int alignmentBaseline = 4;
  static const int all = 5;
  static const int animation = 6;
  static const int animationDelay = 7;
  static const int animationDirection = 8;
  static const int animationDuration = 9;
  static const int animationFillMode = 10;
  static const int animationIterationCount = 11;
  static const int animationName = 12;
  static const int animationPlayState = 13;
  static const int animationTimingFunction = 14;
  static const int appearance = 15;
  static const int backdropFilter = 16;
  static const int backfaceVisibility = 17;
  static const int background = 18;
  static const int backgroundAttachment = 19;
  static const int backgroundClip = 20;
  static const int backgroundColor = 21;
  static const int backgroundImage = 22;
  static const int backgroundOrigin = 23;
  static const int backgroundPosition = 24;
  static const int backgroundPositionX = 25;
  static const int backgroundPositionY = 26;
  static const int backgroundRepeat = 27;
  static const int backgroundSize = 28;
  static const int baselineShift = 29;
  static const int blockSize = 30;
  static const int border = 31;
  static const int borderBlockEnd = 32;
  static const int borderBlockEndColor = 33;
  static const int borderBlockEndStyle = 34;
  static const int borderBlockEndWidth = 35;
  static const int borderBlockStart = 36;
  static const int borderBlockStartColor = 37;
  static const int borderBlockStartStyle = 38;
  static const int borderBlockStartWidth = 39;
  static const int borderBottom = 40;
  static const int borderBottomColor = 41;
  static const int borderBottomLeftRadius = 42;
  static const int borderBottomRightRadius = 43;
  static const int borderBottomStyle = 44;
  static const int borderBottomWidth = 45;
  static const int borderCollapse = 46;
  static const int borderColor = 47;
  static const int borderImage = 48;
  static const int borderImageOutset = 49;
  static const int borderImageRepeat = 50;
  static const int borderImageSlice = 51;
  static const int borderImageSource = 52;
  static const int borderImageWidth = 53;
  static const int borderInlineEnd = 54;
  static const int borderInlineEndColor = 55;
  static const int borderInlineEndStyle = 56;
  static const int borderInlineEndWidth = 57;
  static const int borderInlineStart = 58;
  static const int borderInlineStartColor = 59;
  static const int borderInlineStartStyle = 60;
  static const int borderInlineStartWidth = 61;
  static const int borderLeft = 62;
  static const int borderLeftColor = 63;
  static const int borderLeftStyle = 64;
  static const int borderLeftWidth = 65;
  static const int borderRadius = 66;
  static const int borderRight = 67;
  static const int borderRightColor = 68;
  static const int borderRightStyle = 69;
  static const int borderRightWidth = 70;
  static const int borderSpacing = 71;
  static const int borderStyle = 72;
  static const int borderTop = 73;
  static const int borderTopColor = 74;
  static const int borderTopLeftRadius = 75;
  static const int borderTopRightRadius = 76;
  static const int borderTopStyle = 77;
  static const int borderTopWidth = 78;
  static const int borderWidth = 79;
  static const int bottom = 80;
  static const int boxDecorationBreak = 81;
  static const int boxShadow = 82;
  static const int boxSizing = 83;
  static const int breakAfter = 84;
  static const int breakBefore = 85;
  static const int breakInside = 86;
  static const int captionSide = 87;
  static const int caretColor = 88;
  static const int clear = 89;
  static const int clip = 90;
  static const int clipPath = 91;
  static const int clipRule = 92;
  static const int color = 93;
  static const int colorInterpolation = 94;
  static const int colorInterpolationFilters = 95;
  static const int columnCount = 96;
  static const int columnFill = 97;
  static const int columnGap = 98;
  static const int columnRule = 99;
  static const int columnRuleColor = 100;
  static const int columnRuleStyle = 101;
  static const int columnRuleWidth = 102;
  static const int columnSpan = 103;
  static const int columnWidth = 104;
  static const int columns = 105;
  static const int composes = 106;
  static const int container = 107;
  static const int containerName = 108;
  static const int containerType = 109;
  static const int content = 110;
  static const int counterIncrement = 111;
  static const int counterReset = 112;
  static const int cssFloat = 113;
  static const int cssText = 114;
  static const int cursor = 115;
  static const int direction = 116;
  static const int display = 117;
  static const int dominantBaseline = 118;
  static const int emptyCells = 119;
  static const int fill = 120;
  static const int fillOpacity = 121;
  static const int fillRule = 122;
  static const int filter = 123;
  static const int flex = 124;
  static const int flexBasis = 125;
  static const int flexDirection = 126;
  static const int flexFlow = 127;
  static const int flexGrow = 128;
  static const int flexShrink = 129;
  static const int flexWrap = 130;
  static const int float = 131;
  static const int floodColor = 132;
  static const int floodOpacity = 133;
  static const int font = 134;
  static const int fontFamily = 135;
  static const int fontFeatureSettings = 136;
  static const int fontKerning = 137;
  static const int fontSize = 138;
  static const int fontSizeAdjust = 139;
  static const int fontStretch = 140;
  static const int fontStyle = 141;
  static const int fontSynthesis = 142;
  static const int fontVariant = 143;
  static const int fontVariantCaps = 144;
  static const int fontVariantEastAsian = 145;
  static const int fontVariantLigatures = 146;
  static const int fontVariantNumeric = 147;
  static const int fontVariantPosition = 148;
  static const int fontWeight = 149;
  static const int gap = 150;
  static const int glyphOrientationVertical = 151;
  static const int grid = 152;
  static const int gridArea = 153;
  static const int gridAutoColumns = 154;
  static const int gridAutoFlow = 155;
  static const int gridAutoRows = 156;
  static const int gridColumn = 157;
  static const int gridColumnEnd = 158;
  static const int gridColumnGap = 159;
  static const int gridColumnStart = 160;
  static const int gridGap = 161;
  static const int gridRow = 162;
  static const int gridRowEnd = 163;
  static const int gridRowGap = 164;
  static const int gridRowStart = 165;
  static const int gridTemplate = 166;
  static const int gridTemplateAreas = 167;
  static const int gridTemplateColumns = 168;
  static const int gridTemplateRows = 169;
  static const int height = 170;
  static const int hyphens = 171;
  static const int imageOrientation = 172;
  static const int imageRendering = 173;
  static const int initialLetter = 174;
  static const int inlineSize = 175;
  static const int inset = 176;
  static const int justifyContent = 177;
  static const int justifyItems = 178;
  static const int justifySelf = 179;
  static const int left = 180;
  static const int letterSpacing = 181;
  static const int lightingColor = 182;
  static const int lineBreak = 183;
  static const int lineHeight = 184;
  static const int listStyle = 185;
  static const int listStyleImage = 186;
  static const int listStylePosition = 187;
  static const int listStyleType = 188;
  static const int margin = 189;
  static const int marginBlockEnd = 190;
  static const int marginBlockStart = 191;
  static const int marginBottom = 192;
  static const int marginInlineEnd = 193;
  static const int marginInlineStart = 194;
  static const int marginLeft = 195;
  static const int marginRight = 196;
  static const int marginTop = 197;
  static const int marker = 198;
  static const int markerEnd = 199;
  static const int markerMid = 200;
  static const int markerStart = 201;
  static const int mask = 202;
  static const int maskComposite = 203;
  static const int maskImage = 204;
  static const int maskOrigin = 205;
  static const int maskPosition = 206;
  static const int maskRepeat = 207;
  static const int maskSize = 208;
  static const int maskType = 209;
  static const int maxBlockSize = 210;
  static const int maxHeight = 211;
  static const int maxInlineSize = 212;
  static const int maxWidth = 213;
  static const int minBlockSize = 214;
  static const int minHeight = 215;
  static const int minInlineSize = 216;
  static const int minWidth = 217;
  static const int objectFit = 218;
  static const int objectPosition = 219;
  static const int opacity = 220;
  static const int order = 221;
  static const int orphans = 222;
  static const int outline = 223;
  static const int outlineColor = 224;
  static const int outlineOffset = 225;
  static const int outlineStyle = 226;
  static const int outlineWidth = 227;
  static const int overflow = 228;
  static const int overflowAnchor = 229;
  static const int overflowWrap = 230;
  static const int overflowX = 231;
  static const int overflowY = 232;
  static const int overscrollBehavior = 233;
  static const int overscrollBehaviorBlock = 234;
  static const int overscrollBehaviorInline = 235;
  static const int overscrollBehaviorX = 236;
  static const int overscrollBehaviorY = 237;
  static const int padding = 238;
  static const int paddingBlockEnd = 239;
  static const int paddingBlockStart = 240;
  static const int paddingBottom = 241;
  static const int paddingInlineEnd = 242;
  static const int paddingInlineStart = 243;
  static const int paddingLeft = 244;
  static const int paddingRight = 245;
  static const int paddingTop = 246;
  static const int pageBreakAfter = 247;
  static const int pageBreakBefore = 248;
  static const int pageBreakInside = 249;
  static const int paintOrder = 250;
  static const int perspective = 251;
  static const int perspectiveOrigin = 252;
  static const int placeContent = 253;
  static const int placeItems = 254;
  static const int placeSelf = 255;
  static const int pointerEvents = 256;
  static const int position = 257;
  static const int printColorAdjust = 258;
  static const int quotes = 259;
  static const int resize = 260;
  static const int right = 261;
  static const int rotate = 262;
  static const int rowGap = 263;
  static const int rubyAlign = 264;
  static const int rubyPosition = 265;
  static const int scale = 266;
  static const int scrollBehavior = 267;
  static const int shapeRendering = 268;
  static const int stopColor = 269;
  static const int stopOpacity = 270;
  static const int stroke = 271;
  static const int strokeDasharray = 272;
  static const int strokeDashoffset = 273;
  static const int strokeLinecap = 274;
  static const int strokeLinejoin = 275;
  static const int strokeMiterlimit = 276;
  static const int strokeOpacity = 277;
  static const int strokeWidth = 278;
  static const int tabSize = 279;
  static const int tableLayout = 280;
  static const int textAlign = 281;
  static const int textAlignLast = 282;
  static const int textAnchor = 283;
  static const int textCombineUpright = 284;
  static const int textDecoration = 285;
  static const int textDecorationColor = 286;
  static const int textDecorationLine = 287;
  static const int textDecorationSkip = 288;
  static const int textDecorationStyle = 289;
  static const int textEmphasis = 290;
  static const int textEmphasisColor = 291;
  static const int textEmphasisPosition = 292;
  static const int textEmphasisStyle = 293;
  static const int textIndent = 294;
  static const int textJustify = 295;
  static const int textOrientation = 296;
  static const int textOverflow = 297;
  static const int textRendering = 298;
  static const int textShadow = 299;
  static const int textSizeAdjust = 300;
  static const int textTransform = 301;
  static const int textUnderlinePosition = 302;
  static const int top = 303;
  static const int touchAction = 304;
  static const int transform = 305;
  static const int transformBox = 306;
  static const int transformOrigin = 307;
  static const int transformStyle = 308;
  static const int transition = 309;
  static const int transitionDelay = 310;
  static const int transitionDuration = 311;
  static const int transitionProperty = 312;
  static const int transitionTimingFunction = 313;
  static const int translate = 314;
  static const int unicodeBidi = 315;
  static const int userSelect = 316;
  static const int verticalAlign = 317;
  static const int visibility = 318;
  static const int whiteSpace = 319;
  static const int widows = 320;
  static const int width = 321;
  static const int willChange = 322;
  static const int wordBreak = 323;
  static const int wordSpacing = 324;
  static const int wordWrap = 325;
  static const int writingMode = 326;
  static const int zIndex = 327;
  static const int zoom = 328;
}

/// Lowercase property name to [D] kind.
const Map<String, int> knownDeclarations = {
  'align-content': D.alignContent,
  'align-items': D.alignItems,
  'align-self': D.alignSelf,
  'alignment-baseline': D.alignmentBaseline,
  'all': D.all,
  'animation': D.animation,
  'animation-delay': D.animationDelay,
  'animation-direction': D.animationDirection,
  'animation-duration': D.animationDuration,
  'animation-fill-mode': D.animationFillMode,
  'animation-iteration-count': D.animationIterationCount,
  'animation-name': D.animationName,
  'animation-play-state': D.animationPlayState,
  'animation-timing-function': D.animationTimingFunction,
  'appearance': D.appearance,
  'backdrop-filter': D.backdropFilter,
  'backface-visibility': D.backfaceVisibility,
  'background': D.background,
  'background-attachment': D.backgroundAttachment,
  'background-clip': D.backgroundClip,
  'background-color': D.backgroundColor,
  'background-image': D.backgroundImage,
  'background-origin': D.backgroundOrigin,
  'background-position': D.backgroundPosition,
  'background-position-x': D.backgroundPositionX,
  'background-position-y': D.backgroundPositionY,
  'background-repeat': D.backgroundRepeat,
  'background-size': D.backgroundSize,
  'baseline-shift': D.baselineShift,
  'block-size': D.blockSize,
  'border': D.border,
  'border-block-end': D.borderBlockEnd,
  'border-block-end-color': D.borderBlockEndColor,
  'border-block-end-style': D.borderBlockEndStyle,
  'border-block-end-width': D.borderBlockEndWidth,
  'border-block-start': D.borderBlockStart,
  'border-block-start-color': D.borderBlockStartColor,
  'border-block-start-style': D.borderBlockStartStyle,
  'border-block-start-width': D.borderBlockStartWidth,
  'border-bottom': D.borderBottom,
  'border-bottom-color': D.borderBottomColor,
  'border-bottom-left-radius': D.borderBottomLeftRadius,
  'border-bottom-right-radius': D.borderBottomRightRadius,
  'border-bottom-style': D.borderBottomStyle,
  'border-bottom-width': D.borderBottomWidth,
  'border-collapse': D.borderCollapse,
  'border-color': D.borderColor,
  'border-image': D.borderImage,
  'border-image-outset': D.borderImageOutset,
  'border-image-repeat': D.borderImageRepeat,
  'border-image-slice': D.borderImageSlice,
  'border-image-source': D.borderImageSource,
  'border-image-width': D.borderImageWidth,
  'border-inline-end': D.borderInlineEnd,
  'border-inline-end-color': D.borderInlineEndColor,
  'border-inline-end-style': D.borderInlineEndStyle,
  'border-inline-end-width': D.borderInlineEndWidth,
  'border-inline-start': D.borderInlineStart,
  'border-inline-start-color': D.borderInlineStartColor,
  'border-inline-start-style': D.borderInlineStartStyle,
  'border-inline-start-width': D.borderInlineStartWidth,
  'border-left': D.borderLeft,
  'border-left-color': D.borderLeftColor,
  'border-left-style': D.borderLeftStyle,
  'border-left-width': D.borderLeftWidth,
  'border-radius': D.borderRadius,
  'border-right': D.borderRight,
  'border-right-color': D.borderRightColor,
  'border-right-style': D.borderRightStyle,
  'border-right-width': D.borderRightWidth,
  'border-spacing': D.borderSpacing,
  'border-style': D.borderStyle,
  'border-top': D.borderTop,
  'border-top-color': D.borderTopColor,
  'border-top-left-radius': D.borderTopLeftRadius,
  'border-top-right-radius': D.borderTopRightRadius,
  'border-top-style': D.borderTopStyle,
  'border-top-width': D.borderTopWidth,
  'border-width': D.borderWidth,
  'bottom': D.bottom,
  'box-decoration-break': D.boxDecorationBreak,
  'box-shadow': D.boxShadow,
  'box-sizing': D.boxSizing,
  'break-after': D.breakAfter,
  'break-before': D.breakBefore,
  'break-inside': D.breakInside,
  'caption-side': D.captionSide,
  'caret-color': D.caretColor,
  'clear': D.clear,
  'clip': D.clip,
  'clip-path': D.clipPath,
  'clip-rule': D.clipRule,
  'color': D.color,
  'color-interpolation': D.colorInterpolation,
  'color-interpolation-filters': D.colorInterpolationFilters,
  'column-count': D.columnCount,
  'column-fill': D.columnFill,
  'column-gap': D.columnGap,
  'column-rule': D.columnRule,
  'column-rule-color': D.columnRuleColor,
  'column-rule-style': D.columnRuleStyle,
  'column-rule-width': D.columnRuleWidth,
  'column-span': D.columnSpan,
  'column-width': D.columnWidth,
  'columns': D.columns,
  'composes': D.composes,
  'container': D.container,
  'container-name': D.containerName,
  'container-type': D.containerType,
  'content': D.content,
  'counter-increment': D.counterIncrement,
  'counter-reset': D.counterReset,
  'css-float': D.cssFloat,
  'css-text': D.cssText,
  'cursor': D.cursor,
  'direction': D.direction,
  'display': D.display,
  'dominant-baseline': D.dominantBaseline,
  'empty-cells': D.emptyCells,
  'fill': D.fill,
  'fill-opacity': D.fillOpacity,
  'fill-rule': D.fillRule,
  'filter': D.filter,
  'flex': D.flex,
  'flex-basis': D.flexBasis,
  'flex-direction': D.flexDirection,
  'flex-flow': D.flexFlow,
  'flex-grow': D.flexGrow,
  'flex-shrink': D.flexShrink,
  'flex-wrap': D.flexWrap,
  'float': D.float,
  'flood-color': D.floodColor,
  'flood-opacity': D.floodOpacity,
  'font': D.font,
  'font-family': D.fontFamily,
  'font-feature-settings': D.fontFeatureSettings,
  'font-kerning': D.fontKerning,
  'font-size': D.fontSize,
  'font-size-adjust': D.fontSizeAdjust,
  'font-stretch': D.fontStretch,
  'font-style': D.fontStyle,
  'font-synthesis': D.fontSynthesis,
  'font-variant': D.fontVariant,
  'font-variant-caps': D.fontVariantCaps,
  'font-variant-east-asian': D.fontVariantEastAsian,
  'font-variant-ligatures': D.fontVariantLigatures,
  'font-variant-numeric': D.fontVariantNumeric,
  'font-variant-position': D.fontVariantPosition,
  'font-weight': D.fontWeight,
  'gap': D.gap,
  'glyph-orientation-vertical': D.glyphOrientationVertical,
  'grid': D.grid,
  'grid-area': D.gridArea,
  'grid-auto-columns': D.gridAutoColumns,
  'grid-auto-flow': D.gridAutoFlow,
  'grid-auto-rows': D.gridAutoRows,
  'grid-column': D.gridColumn,
  'grid-column-end': D.gridColumnEnd,
  'grid-column-gap': D.gridColumnGap,
  'grid-column-start': D.gridColumnStart,
  'grid-gap': D.gridGap,
  'grid-row': D.gridRow,
  'grid-row-end': D.gridRowEnd,
  'grid-row-gap': D.gridRowGap,
  'grid-row-start': D.gridRowStart,
  'grid-template': D.gridTemplate,
  'grid-template-areas': D.gridTemplateAreas,
  'grid-template-columns': D.gridTemplateColumns,
  'grid-template-rows': D.gridTemplateRows,
  'height': D.height,
  'hyphens': D.hyphens,
  'image-orientation': D.imageOrientation,
  'image-rendering': D.imageRendering,
  'initial-letter': D.initialLetter,
  'inline-size': D.inlineSize,
  'inset': D.inset,
  'justify-content': D.justifyContent,
  'justify-items': D.justifyItems,
  'justify-self': D.justifySelf,
  'left': D.left,
  'letter-spacing': D.letterSpacing,
  'lighting-color': D.lightingColor,
  'line-break': D.lineBreak,
  'line-height': D.lineHeight,
  'list-style': D.listStyle,
  'list-style-image': D.listStyleImage,
  'list-style-position': D.listStylePosition,
  'list-style-type': D.listStyleType,
  'margin': D.margin,
  'margin-block-end': D.marginBlockEnd,
  'margin-block-start': D.marginBlockStart,
  'margin-bottom': D.marginBottom,
  'margin-inline-end': D.marginInlineEnd,
  'margin-inline-start': D.marginInlineStart,
  'margin-left': D.marginLeft,
  'margin-right': D.marginRight,
  'margin-top': D.marginTop,
  'marker': D.marker,
  'marker-end': D.markerEnd,
  'marker-mid': D.markerMid,
  'marker-start': D.markerStart,
  'mask': D.mask,
  'mask-composite': D.maskComposite,
  'mask-image': D.maskImage,
  'mask-origin': D.maskOrigin,
  'mask-position': D.maskPosition,
  'mask-repeat': D.maskRepeat,
  'mask-size': D.maskSize,
  'mask-type': D.maskType,
  'max-block-size': D.maxBlockSize,
  'max-height': D.maxHeight,
  'max-inline-size': D.maxInlineSize,
  'max-width': D.maxWidth,
  'min-block-size': D.minBlockSize,
  'min-height': D.minHeight,
  'min-inline-size': D.minInlineSize,
  'min-width': D.minWidth,
  'object-fit': D.objectFit,
  'object-position': D.objectPosition,
  'opacity': D.opacity,
  'order': D.order,
  'orphans': D.orphans,
  'outline': D.outline,
  'outline-color': D.outlineColor,
  'outline-offset': D.outlineOffset,
  'outline-style': D.outlineStyle,
  'outline-width': D.outlineWidth,
  'overflow': D.overflow,
  'overflow-anchor': D.overflowAnchor,
  'overflow-wrap': D.overflowWrap,
  'overflow-x': D.overflowX,
  'overflow-y': D.overflowY,
  'overscroll-behavior': D.overscrollBehavior,
  'overscroll-behavior-block': D.overscrollBehaviorBlock,
  'overscroll-behavior-inline': D.overscrollBehaviorInline,
  'overscroll-behavior-x': D.overscrollBehaviorX,
  'overscroll-behavior-y': D.overscrollBehaviorY,
  'padding': D.padding,
  'padding-block-end': D.paddingBlockEnd,
  'padding-block-start': D.paddingBlockStart,
  'padding-bottom': D.paddingBottom,
  'padding-inline-end': D.paddingInlineEnd,
  'padding-inline-start': D.paddingInlineStart,
  'padding-left': D.paddingLeft,
  'padding-right': D.paddingRight,
  'padding-top': D.paddingTop,
  'page-break-after': D.pageBreakAfter,
  'page-break-before': D.pageBreakBefore,
  'page-break-inside': D.pageBreakInside,
  'paint-order': D.paintOrder,
  'perspective': D.perspective,
  'perspective-origin': D.perspectiveOrigin,
  'place-content': D.placeContent,
  'place-items': D.placeItems,
  'place-self': D.placeSelf,
  'pointer-events': D.pointerEvents,
  'position': D.position,
  'print-color-adjust': D.printColorAdjust,
  'quotes': D.quotes,
  'resize': D.resize,
  'right': D.right,
  'rotate': D.rotate,
  'row-gap': D.rowGap,
  'ruby-align': D.rubyAlign,
  'ruby-position': D.rubyPosition,
  'scale': D.scale,
  'scroll-behavior': D.scrollBehavior,
  'shape-rendering': D.shapeRendering,
  'stop-color': D.stopColor,
  'stop-opacity': D.stopOpacity,
  'stroke': D.stroke,
  'stroke-dasharray': D.strokeDasharray,
  'stroke-dashoffset': D.strokeDashoffset,
  'stroke-linecap': D.strokeLinecap,
  'stroke-linejoin': D.strokeLinejoin,
  'stroke-miterlimit': D.strokeMiterlimit,
  'stroke-opacity': D.strokeOpacity,
  'stroke-width': D.strokeWidth,
  'tab-size': D.tabSize,
  'table-layout': D.tableLayout,
  'text-align': D.textAlign,
  'text-align-last': D.textAlignLast,
  'text-anchor': D.textAnchor,
  'text-combine-upright': D.textCombineUpright,
  'text-decoration': D.textDecoration,
  'text-decoration-color': D.textDecorationColor,
  'text-decoration-line': D.textDecorationLine,
  'text-decoration-skip': D.textDecorationSkip,
  'text-decoration-style': D.textDecorationStyle,
  'text-emphasis': D.textEmphasis,
  'text-emphasis-color': D.textEmphasisColor,
  'text-emphasis-position': D.textEmphasisPosition,
  'text-emphasis-style': D.textEmphasisStyle,
  'text-indent': D.textIndent,
  'text-justify': D.textJustify,
  'text-orientation': D.textOrientation,
  'text-overflow': D.textOverflow,
  'text-rendering': D.textRendering,
  'text-shadow': D.textShadow,
  'text-size-adjust': D.textSizeAdjust,
  'text-transform': D.textTransform,
  'text-underline-position': D.textUnderlinePosition,
  'top': D.top,
  'touch-action': D.touchAction,
  'transform': D.transform,
  'transform-box': D.transformBox,
  'transform-origin': D.transformOrigin,
  'transform-style': D.transformStyle,
  'transition': D.transition,
  'transition-delay': D.transitionDelay,
  'transition-duration': D.transitionDuration,
  'transition-property': D.transitionProperty,
  'transition-timing-function': D.transitionTimingFunction,
  'translate': D.translate,
  'unicode-bidi': D.unicodeBidi,
  'user-select': D.userSelect,
  'vertical-align': D.verticalAlign,
  'visibility': D.visibility,
  'white-space': D.whiteSpace,
  'widows': D.widows,
  'width': D.width,
  'will-change': D.willChange,
  'word-break': D.wordBreak,
  'word-spacing': D.wordSpacing,
  'word-wrap': D.wordWrap,
  'writing-mode': D.writingMode,
  'z-index': D.zIndex,
  'zoom': D.zoom,
};

Map<String, String>? _oneCharTypos;

/// esbuild `MaybeCorrectDeclarationTypo` (via `helpers.TypoDetector`).
String? maybeCorrectDeclarationTypo(String text) {
  // Ignore CSS variables, which should not be corrected to CSS properties.
  if (text.startsWith('--')) return null;

  final typos = _oneCharTypos ??= () {
    final map = <String, String>{};
    // Add all combinations of each valid word with one character missing.
    for (final correct in knownDeclarations.keys) {
      if (correct.length > 3) {
        for (var i = 0; i < correct.length; i++) {
          map[correct.substring(0, i) + correct.substring(i + 1)] = correct;
        }
      }
    }
    return map;
  }();

  // Check for a single deleted character.
  final corrected = typos[text];
  if (corrected != null) return corrected;

  // Check for a single misplaced character.
  for (var i = 0; i < text.length; i++) {
    final c = typos[text.substring(0, i) + text.substring(i + 1)];
    if (c != null) return c;
  }
  return null;
}
