// 01_Rate.ijm  -  rater kit, Iba1 / CD86 validation
// Fiji: Plugins > Macros > Run...  and choose this file.
// Progress is saved after every image. Running the macro again continues where you stopped.

requires("1.53t");
var NOTCHOSEN = "(not chosen yet)";
var STOP = "Stop here, continue later";
var AUTO = false;

args = getArgument();
if (args == "") {
	Dialog.create("Rater kit");
	Dialog.addDirectory("Rater kit folder (contains T1, T2, T3)", "");
	Dialog.addString("Your initials", "", 6);
	Dialog.addChoice("Task", newArray("T1  Object audit (about 10 min)", "T2  CD86 yes / no (about 5 min)", "T3  Click cells (about 25 min)"));
	Dialog.show();
	kit = Dialog.getString();
	ini = Dialog.getString();
	task = substring(Dialog.getChoice(), 0, 2);
} else {
	// headless test: kit=...;rater=XY;task=T1;auto=1
	kit = val(args, "kit"); ini = val(args, "rater"); task = val(args, "task"); av = val(args, "auto"); AUTO = (av == "1");
}
kit = replace(kit, "\\\\", "/");
if (!endsWith(kit, "/")) kit = kit + "/";
ini = toUpperCase(String.trim(ini));
ini = replace(ini, "[^A-Z0-9]", "");
if (ini == "") exit("Please enter your initials.");
if (!File.isDirectory(kit + task)) exit("Folder " + task + " not found in\n" + kit + "\nSelect the rater kit folder that contains T1, T2 and T3.");
if (!File.isDirectory(kit + "results")) File.makeDirectory(kit + "results");

// image list in an order that is random but fixed for each rater
all = getFileList(kit + task);
files = newArray();
for (i = 0; i < all.length; i++) if (endsWith(toLowerCase(all[i]), ".tif")) files = Array.concat(files, all[i]);
seed = 17;
for (i = 0; i < lengthOf(ini); i++) seed = seed * 31 + charCodeAt(ini, i);
seed = seed % 1000003 + 1000 * parseInt(substring(task, 1, 2));
random("seed", seed);
for (j = files.length - 1; j > 0; j--) { m = floor(random * (j + 1)); t = files[j]; files[j] = files[m]; files[m] = t; }

out = kit + "results/" + ini + "_" + task + ".csv";
if (!File.exists(out)) {
	if (task == "T3") File.saveString("code,n_cells,seconds,finished\n", out);
	else File.saveString("code,answer,seconds,finished\n", out);
}
pts = kit + "results/" + ini + "_T3_points.csv";
if (task == "T3" && !File.exists(pts)) File.saveString("code,x,y\n", pts);
done = doneCodes(out);
nTotal = files.length;
nDone = 0;
for (i = 0; i < nTotal; i++) { cd = File.getNameWithoutExtension(files[i]); if (isDone(done, cd)) nDone++; }
if (nDone == nTotal) exit("Task " + task + " is complete for " + ini + ". Thank you!\nResults: " + out);

// instructions
if (task == "T1") {
	q = "The yellow line outlines ONE object that the software found. What is inside the line?";
	items = newArray(NOTCHOSEN, "One cell (cell body, with or without processes)", "Fragment of a cell (e.g. a process, no cell body)", "Several cells merged (two or more cell bodies)", "No cell (artifact or background)", "Cannot tell", STOP);
	intro = "T1 - Object audit\n \nGreen = Iba1, blue = DAPI. Each image shows one object found by the software (yellow outline).\n" +
		"Decide what the outlined object is:\n" +
		"  - One cell: it contains one Iba1+ cell body (processes may or may not be included)\n" +
		"  - Fragment: part of a cell without its cell body, e.g. a separated process\n" +
		"  - Several cells merged: two or more cell bodies inside one outline\n" +
		"  - No cell: debris, background, autofluorescence\n \n" +
		"Judge quickly; about 3 seconds per image is fine. " + nTotal + " images.";
} else if (task == "T2") {
	q = "Is the outlined Iba1+ cell CD86-positive (magenta)?";
	items = newArray(NOTCHOSEN, "CD86-positive", "CD86-negative", "Cannot tell / not a cell", STOP);
	intro = "T2 - CD86\n \nGreen = Iba1, blue = DAPI, magenta = CD86. The yellow line outlines one Iba1+ object.\n" +
		"Decide whether this cell expresses CD86 (magenta signal on the cell, not just nearby).\n" +
		"You can switch channels with Image > Color > Channels Tool.\n \n" + nTotal + " images.";
} else {
	intro = "T3 - Click cells\n \nGreen = Iba1, blue = DAPI. The multi-point tool is selected.\n" +
		"Click once on the centre of every Iba1+ cell body that contains a DAPI nucleus.\n" +
		"  - Click on the nucleus (blue) only if Iba1 (green) clearly surrounds or caps it as a cell body.\n" +
		"  - A nucleus that merely lies next to a thin green process or a few green dots does NOT count.\n" +
		"  - If you are not sure, do not click.\n" +
		"  - Count a cell if the centre of its body lies inside the image.\n" +
		"  - Alt-click (Option-click on Mac) on a point removes it.\n" +
		"Click OK in the small window when the image is done. 'Cancel' stops; the current image is then not saved.\n \n" + nTotal + " images.";
}
if (!AUTO) {
	if (nDone > 0) intro = intro + "\n \nWelcome back: " + nDone + " of " + nTotal + " already done.";
	showMessage("Rater kit - " + ini, intro);
}

// main loop
setBatchMode(AUTO);
k = nDone;
for (i = 0; i < nTotal; i++) {
	code = File.getNameWithoutExtension(files[i]);
	if (isDone(done, code)) continue;
	k++;
	open(kit + task + "/" + files[i]);
	if (is("composite")) Stack.setDisplayMode("composite");
	if (!AUTO) { if (getWidth() <= 200) run("Set... ", "zoom=400"); else run("Set... ", "zoom=200"); }
	t0 = getTime();
	if (task == "T3") {
		if (!AUTO) setTool("multipoint");
		run("Select None");
		if (!AUTO) waitForUser("T3  " + k + " / " + nTotal, "Click every nucleus that is clearly surrounded by an Iba1+ cell body.\nNot sure = do not click. Alt-click removes a point.\nThen click OK.");
		else makeSelection("point", newArray(10, 50, 90), newArray(20, 60, 100));
		n = 0;
		if (selectionType() == 10) {
			getSelectionCoordinates(xs, ys);
			n = xs.length;
			s = "";
			for (p = 0; p < n; p++) s = s + code + "," + d2s(xs[p], 1) + "," + d2s(ys[p], 1) + "\n";
			File.append(substring(s, 0, lengthOf(s) - 1), pts);
		} else if (!AUTO) {
			if (!getBoolean("No points were clicked on this image. Is that correct (no cells)?")) {
				close("*"); i--; k--; continue;   // show the same image again
			}
		}
		File.append(code + "," + n + "," + d2s((getTime() - t0) / 1000, 1) + "," + stamp(), out);
	} else {
		ans = NOTCHOSEN;
		if (AUTO) ans = items[1 + floor(random * (items.length - 2))];
		while (ans == NOTCHOSEN) {
			Dialog.createNonBlocking(task + "  " + k + " / " + nTotal);
			Dialog.addMessage(q);
			Dialog.addRadioButtonGroup("", items, items.length, 1, NOTCHOSEN);
			Dialog.setLocation(screenWidth - 520, 120);
			Dialog.show();
			ans = Dialog.getRadioButton();
		}
		if (ans == STOP) { close("*"); exit("Stopped. " + (k - 1) + " of " + nTotal + " done.\nRun the macro again to continue."); }
		File.append(code + "," + q2(ans) + "," + d2s((getTime() - t0) / 1000, 1) + "," + stamp(), out);
	}
	close("*");
}
setBatchMode(false);
if (!AUTO) showMessage("Rater kit", "Task " + task + " complete. Thank you!\nResults are in:\n" + kit + "results/");
print("Task " + task + " complete for " + ini);

// ---------------------------------------------------------------- functions
function val(a, key) {
	parts = split(a, ";");
	for (j = 0; j < parts.length; j++) { kv = split(parts[j], "="); if (kv.length == 2 && kv[0] == key) return kv[1]; }
	return "";
}
function doneCodes(path) {
	txt = File.openAsString(path);
	lines = split(txt, "\n");
	s = "|";
	for (j = 1; j < lines.length; j++) { c = split(lines[j], ","); if (c.length > 0) s = s + c[0] + "|"; }
	return s;
}
function isDone(s, c) { p = indexOf(s, "|" + c + "|"); if (p >= 0) return true; return false; }
function q2(s) { return "\"" + s + "\""; }
function stamp() { getDateAndTime(y, mo, dw, d, h, mi, se, ms); return "" + y + "-" + IJ.pad(mo + 1, 2) + "-" + IJ.pad(d, 2) + " " + IJ.pad(h, 2) + ":" + IJ.pad(mi, 2) + ":" + IJ.pad(se, 2); }
