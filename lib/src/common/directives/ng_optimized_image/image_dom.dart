// The browser APIs `NgOptimizedImage` reads, on other platforms: nothing is
// loaded or rendered there.

/// Calls `callback` with the URL of the image which is the Largest
/// Contentful Paint candidate, each time it changes. Returns a function that
/// stops it, or null when the platform does not report it.
void Function()? observeLcpImages(void Function(String src) callback) => null;

/// The URL of the page.
String get pageUrl => '';

/// Whether the image is already loaded.
bool isImageLoaded(Object image) => false;

/// What the checks of a loaded image compare.
ImageSize? imageSize(Object image) => null;

/// The sizes of an image.
typedef ImageSize = ({
  num intrinsicWidth,
  num intrinsicHeight,
  num renderedWidth,
  num renderedHeight,
  num clientHeight,
});
