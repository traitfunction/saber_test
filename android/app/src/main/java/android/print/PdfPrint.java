package android.print;

import android.os.CancellationSignal;
import android.os.ParcelFileDescriptor;
import java.io.File;
import java.io.IOException;

public class PdfPrint {
    public interface Callback {
        void onSuccess(String filePath);
        void onError(String message);
    }

    private final PrintAttributes printAttributes;

    public PdfPrint(PrintAttributes printAttributes) {
        this.printAttributes = printAttributes;
    }

    public void print(final PrintDocumentAdapter printAdapter, final File outputFile, final Callback callback) {
        try {
            File parent = outputFile.getParentFile();
            if (parent != null && !parent.exists()) {
                parent.mkdirs();
            }
            if (outputFile.exists()) {
                outputFile.delete();
            }
            outputFile.createNewFile();
        } catch (IOException e) {
            callback.onError("Cannot create output PDF file: " + e.getMessage());
            return;
        }

        final CancellationSignal cancellationSignal = new CancellationSignal();
        printAdapter.onLayout(null, printAttributes, cancellationSignal, new PrintDocumentAdapter.LayoutResultCallback() {
            @Override
            public void onLayoutFinished(PrintDocumentInfo info, boolean changed) {
                ParcelFileDescriptor pfd = null;
                try {
                    pfd = ParcelFileDescriptor.open(outputFile, ParcelFileDescriptor.MODE_READ_WRITE);
                } catch (Exception e) {
                    callback.onError("Cannot open output PDF descriptor: " + e.getMessage());
                    return;
                }

                final ParcelFileDescriptor finalPfd = pfd;
                printAdapter.onWrite(
                        new PageRange[]{PageRange.ALL_PAGES},
                        finalPfd,
                        cancellationSignal,
                        new PrintDocumentAdapter.WriteResultCallback() {
                            @Override
                            public void onWriteFinished(PageRange[] pages) {
                                closeQuietly(finalPfd);
                                try {
                                    printAdapter.onFinish();
                                } catch (Exception ignored) {
                                }
                                if (outputFile.exists() && outputFile.length() > 0) {
                                    callback.onSuccess(outputFile.getAbsolutePath());
                                } else {
                                    callback.onError("Generated PDF file is empty.");
                                }
                            }

                            @Override
                            public void onWriteFailed(CharSequence error) {
                                closeQuietly(finalPfd);
                                try {
                                    printAdapter.onFinish();
                                } catch (Exception ignored) {
                                }
                                callback.onError(error != null ? error.toString() : "PDF write failed.");
                            }

                            @Override
                            public void onWriteCancelled() {
                                closeQuietly(finalPfd);
                                try {
                                    printAdapter.onFinish();
                                } catch (Exception ignored) {
                                }
                                callback.onError("PDF write cancelled.");
                            }
                        }
                );
            }

            @Override
            public void onLayoutFailed(CharSequence error) {
                try {
                    printAdapter.onFinish();
                } catch (Exception ignored) {
                }
                callback.onError(error != null ? error.toString() : "PDF layout failed.");
            }

            @Override
            public void onLayoutCancelled() {
                try {
                    printAdapter.onFinish();
                } catch (Exception ignored) {
                }
                callback.onError("PDF layout cancelled.");
            }
        }, null);
    }

    private static void closeQuietly(ParcelFileDescriptor pfd) {
        if (pfd == null) return;
        try {
            pfd.close();
        } catch (IOException ignored) {
        }
    }
}
