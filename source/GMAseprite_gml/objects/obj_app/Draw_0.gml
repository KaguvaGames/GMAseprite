if (testing) {
    draw_clear(make_colour_rgb(28, 30, 44));
    test_draw();
    draw_text(20, 20, "Self-test: " + string(global.test.pass) + " passed, " + string(global.test.fail) + " failed" + (global.test.done ? ", finished" : ""));
}
else demo_draw();
