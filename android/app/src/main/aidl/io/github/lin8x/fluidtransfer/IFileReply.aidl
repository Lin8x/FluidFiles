package io.github.lin8x.fluidtransfer;

/** What the file helper answers, in this order: rows and progress, then one end. */
interface IFileReply {
    void rows(String json) = 1;
    void progress(long bytes, String name) = 2;
    /** errno 0 is fine; [result] depends on the call. */
    void end(int errno, String message, String result) = 3;
}
