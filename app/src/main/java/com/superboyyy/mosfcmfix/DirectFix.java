package com.superboyyy.mosfcmfix;

import android.app.job.*;
import android.content.*;
import android.os.Process;
import java.io.*;
import java.util.concurrent.Executors;
import java.util.concurrent.ExecutorService;

/** Keep su work outside system_server. All state transitions run serially. */
public final class DirectFix {
    private static final int JOB = 42608;
    private static final ExecutorService queue = Executors.newSingleThreadExecutor();
    private static SharedPreferences prefs(Context c) {
        return c.getSharedPreferences("direct_fix", Context.MODE_PRIVATE);
    }
    static boolean enabled(Context c) {
        return prefs(c).getBoolean("enabled", false);
    }
    static void schedule(Context c) {
        JobScheduler js = c.getSystemService(JobScheduler.class);
        if (!enabled(c) && !prefs(c).getBoolean("pending",false)) {
            js.cancel(JOB);
        } else if (js.getPendingJob(JOB) == null) {
            js.schedule(new JobInfo.Builder(JOB, new ComponentName(c, CheckJob.class))
                    .setPeriodic(15 * 60_000L).setPersisted(true).build());
        }
    }
    static synchronized String check(Context c) {
        if (Process.myUid() >= 100000) return "";
        try (BufferedReader r = new BufferedReader(new InputStreamReader(c.getAssets().open("direct.sh"), "UTF-8"))) {
            boolean on = enabled(c);
            StringBuilder sh = new StringBuilder(on ? "mode=on\n" : "mode=off\n");
            for (String line; (line=r.readLine())!=null;) sh.append(line).append('\n');
            String result = MainActivity.Root.run(sh.toString());
            if (result == null) return "";
            if (result.contains("DIRECT_ACTION=")) android.util.Log.i("MOSDirect",result);
            if (!on && result.contains("DIRECT_FLAGS=6") || !on && result.contains("DIRECT_FLAGS=2")) {
                prefs(c).edit().putBoolean("pending", false).apply();
                schedule(c);
            }
            return result;
        } catch (Exception e) {
            android.util.Log.w("MOSDirect","check failed",e);
            return "";
        }
    }
    static void toggle(Context c, boolean on, Runnable done) {
        prefs(c).edit().putBoolean("enabled",on).putBoolean("pending",!on).apply();
        schedule(c);
        queue.execute(() -> { check(c); done.run(); });
    }
    public static final class Events extends BroadcastReceiver {
        @Override public void onReceive(Context c, Intent i) {
            if (!enabled(c) && !prefs(c).getBoolean("pending",false)) return;
            PendingResult p = goAsync();
            queue.execute(() -> {
                try { schedule(c); check(c); } finally { p.finish(); }
            });
        }
    }
    public static final class CheckJob extends JobService {
        @Override public boolean onStartJob(JobParameters p) {
            queue.execute(() -> { try { check(this); } finally { jobFinished(p,false); } });
            return true;
        }
        @Override public boolean onStopJob(JobParameters p) { return false; }
    }
}
