package io.github.rikkachunibyo.rayliminal;

import java.util.regex.Matcher;
import java.util.regex.Pattern;

final class PanelTasks {
    private static final Pattern DISPLAY = Pattern.compile("^\\s*Display #?(\\d+)\\b");

    private PanelTasks() {}

    static boolean contains(String dump, int id, String name) {
        boolean target = false;
        for (String line : dump.split("\n")) {
            Matcher header = DISPLAY.matcher(line);
            if (header.find()) target = header.group(1).equals(Integer.toString(id));
            if (target && line.contains("ActivityRecord{") && line.contains(" " + name + "/")
                    && !line.contains("finishing=true")) return true;
        }
        return false;
    }

}
