package io.github.lin8x.fluidtransfer;

import io.github.lin8x.fluidtransfer.IFileReply;

/** File work in folders Android hides from apps, done by a process Shizuku starts. */
interface IFileHelper {
    /** Shizuku calls this when the app is gone. */
    void destroy() = 16777114;
    oneway void run(int id, String op, in String[] args, IFileReply reply) = 1;
    /** "pause", "resume" or "cancel" for one that's still running. */
    oneway void control(int id, String what) = 2;
}
