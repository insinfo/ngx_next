// The images of the page, outside of a browser: there are none.
import 'image_performance_warning.dart';

/// Calls `onLcpImage` with the URL of the Largest Contentful Paint image each
/// time it changes, and `onLoaded` once the page is loaded. Returns a
/// function that stops it.
void Function()? watchImages(void Function(String src) onLcpImage,
        void Function(Iterable<PageImage> images, num devicePixelRatio) onLoaded) =>
    null;
