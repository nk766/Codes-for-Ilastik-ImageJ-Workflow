// 00_Prepare_RaterKit.ijm
// Builds the rater kit for the validation of the Ilastik-ImageJ workflow (BRB-D-26-01803 revision).
// Run once, by the person who owns the data. Helpers only receive the folder "RaterKit/rater".
//
// What it does, for a random set of sections (one per animal, training sections excluded):
//   T3  one crop per ROI (e.g. penumbra, cortex), placed at random fully inside the saved ROI
//   T1  random Iba1+ objects (as detected by the published settings) shown as small tiles with their outline
//   T2  random larger Iba1+ objects shown with the CD86 channel, for a CD86 yes/no call
//   key detections of three counting variants in every crop (connected components as published,
//       + binary watershed, Otsu on the raw channel), crop masks, and the CD86 pixel overlap of every T2 object
//
// All coordinates and areas are in pixels, as in the published macros.
// Expected input layout (same as the published macros):
//   <raw root>/<animal folder>/<...>_s1_AF488 _ORG.tif, <...>_s1_DAPI_ORG.tif, <...>_s1_AF633 _ORG.tif
//   <raw root>/<animal folder>/Exported data/RoiSet*<...>_s1_*.zip   (ROI sets saved by the published macros)
//   <Iba1 probability folder>/<raw Iba1 name>_Probabilities.tif   (RGB, red = positive class)
//   <CD86 probability folder>/<raw CD86 name>_Probabilities.tif

requires("1.53t");
var excl = newArray();
var OX = "";
var OY = "";
var roiUse = newArray();

// ---------------------------------------------------------------- parameters
args = getArgument();
if (args == "") {
	Dialog.create("Prepare rater kit");
	Dialog.addDirectory("Raw parent folder (one subfolder per animal)", "");
	Dialog.addDirectory("Iba1 probability maps", "");
	Dialog.addDirectory("CD86 probability maps", "");
	Dialog.addDirectory("Output folder (RaterKit is created inside)", "");
	Dialog.addString("Iba1 channel identifier", "AF488");
	Dialog.addString("DAPI channel identifier", "DAPI");
	Dialog.addString("CD86 channel identifier", "AF633");
	Dialog.addNumber("Iba1 probability threshold (0-255)", 100);
	Dialog.addNumber("CD86 probability threshold (0-255)", 103);
	Dialog.addNumber("Minimum object size (px), as published", 10);
	Dialog.addNumber("Minimum object size for T2 tiles (px)", 100);
	Dialog.addNumber("Number of sections (one per animal, groups in turn)", 5);
	Dialog.addNumber("T3 crop size (px; 400 px = ~150 um at 2.643 px/um)", 400);
	Dialog.addNumber("T1 objects per ROI and section", 15);
	Dialog.addNumber("T2 objects per ROI and section", 10);
	Dialog.addNumber("T1 tile size (px)", 160);
	Dialog.addNumber("T2 tile size (px)", 120);
	Dialog.addString("ROIs to use (names in the saved ROI sets, comma-separated)", "Penumbra2,KontralateralerKortex", 40);
	Dialog.addNumber("Random seed", 2026);
	Dialog.addString("Exclude sections whose name contains (ilastik training images + pilot sections)",
		"07dM_43_IHC_Iba1CD86_s2,07dM_46_IHC_Iba1CD86_s1,28dM_24_IHC_Iba1CD86_s2,28dM_25_IHC_Iba1CD86_s1,28dP_13_IHC_Iba1CD86_s2,28dP_20_IHC_Iba1CD86_s2,Sham28d_05_IHC_Iba1CD86_s2,Sham28d_10_IHC_Iba1CD86_s2,07dM_44_IHC_Iba1CD86_1_s2,07dP_34_IHC_Iba1CD86_s2,28dM_25_IHC_Iba1CD86_s3,28dP_20_IHC_Iba1CD86_s1,Sham28d_02_IHC_Iba1CD86_s3", 60);
	Dialog.show();
	rawRoot = Dialog.getString();
	iba1ProbDir = Dialog.getString();
	cd86ProbDir = Dialog.getString();
	outRoot = Dialog.getString();
	iba1ID = Dialog.getString();
	dapiID = Dialog.getString();
	cd86ID = Dialog.getString();
	tIba1 = Dialog.getNumber();
	tCD86 = Dialog.getNumber();
	minPx = Dialog.getNumber();
	somaMinPx = Dialog.getNumber();
	nSections = Dialog.getNumber();
	cropSize = Dialog.getNumber();
	nT1 = Dialog.getNumber();
	nT2 = Dialog.getNumber();
	tile1 = Dialog.getNumber();
	tile2 = Dialog.getNumber();
	roiUseStr = Dialog.getString();
	seed = Dialog.getNumber();
	excludeStr = Dialog.getString();
} else {
	// key=value;key=value (used for headless testing)
	rawRoot = argVal(args, "raw"); iba1ProbDir = argVal(args, "iba1prob"); cd86ProbDir = argVal(args, "cd86prob");
	outRoot = argVal(args, "out");
	iba1ID = argVal(args, "iba1id"); dapiID = argVal(args, "dapiid"); cd86ID = argVal(args, "cd86id");
	tIba1 = parseInt(argVal(args, "tiba1")); tCD86 = parseInt(argVal(args, "tcd86"));
	minPx = parseInt(argVal(args, "minpx")); somaMinPx = parseInt(argVal(args, "somapx"));
	nSections = parseInt(argVal(args, "nsec")); cropSize = parseInt(argVal(args, "crop"));
	nT1 = parseInt(argVal(args, "nt1")); nT2 = parseInt(argVal(args, "nt2"));
	tile1 = parseInt(argVal(args, "tile1")); tile2 = parseInt(argVal(args, "tile2"));
	seed = parseInt(argVal(args, "seed")); excludeStr = argVal(args, "exclude"); roiUseStr = argVal(args, "rois");
}
rawRoot = slash(rawRoot); iba1ProbDir = slash(iba1ProbDir); cd86ProbDir = slash(cd86ProbDir); outRoot = slash(outRoot);
random("seed", seed);
excl = split(excludeStr, ",");
roiUse = newArray();
if (String.trim(roiUseStr) != "") roiUse = split(roiUseStr, ",");
for (i = 0; i < roiUse.length; i++) roiUse[i] = String.trim(roiUse[i]);

// ---------------------------------------------------------------- output folders
kit = outRoot + "RaterKit/";
rater = kit + "rater/";
key = kit + "key/";
mk(kit); mk(rater); mk(rater + "T1/"); mk(rater + "T2/"); mk(rater + "T3/"); mk(rater + "results/");
mk(key); mk(key + "masks/"); mk(key + "methods/"); mk(key + "methods/cc/"); mk(key + "methods/ws/"); mk(key + "methods/otsu/");
if (File.exists(key + "crops.csv")) exit("A rater kit already exists in " + kit + "\nDelete or rename it first.");

File.saveString("raw=" + rawRoot + "\niba1prob=" + iba1ProbDir + "\ncd86prob=" + cd86ProbDir +
	"\nids=" + iba1ID + "," + dapiID + "," + cd86ID + "\nthresholds=" + tIba1 + "," + tCD86 +
	"\nminPx=" + minPx + "\nsomaMinPx=" + somaMinPx + "\nnSections=" + nSections + "\ncropSize=" + cropSize +
	"\nT1perROI=" + nT1 + "\nT2perROI=" + nT2 + "\ntile1=" + tile1 + "\ntile2=" + tile2 + "\nseed=" + seed +
	"\nrois=" + roiUseStr + "\nexclude=" + excludeStr + "\ncreated=" + timestamp() + "\n", key + "settings.txt");
File.saveString("code,section,region,x0,y0,size\n", key + "crops.csv");
File.saveString("code,section,region,cx,cy,area_px,tile_x0,tile_y0\n", key + "objects_T1.csv");
File.saveString("code,section,region,cx,cy,area_px,overlap_px,overlap_fraction,tile_x0,tile_y0\n", key + "objects_T2.csv");
File.saveString("section,animal_folder,iba1_file,dapi_file,cd86_file,iba1_prob,cd86_prob,roi_zip\n", key + "sections.csv");

// ---------------------------------------------------------------- find candidate sections
folders = getFileList(rawRoot);
candFolder = newArray(); candIba1 = newArray(); candDapi = newArray(); candCd86 = newArray();
candP1 = newArray(); candP2 = newArray(); candZip = newArray();
iba1ProbList = getFileList(iba1ProbDir);
cd86ProbList = getFileList(cd86ProbDir);
for (f = 0; f < folders.length; f++) {
	if (!endsWith(folders[f], "/")) continue;
	fl = getFileList(rawRoot + folders[f]);
	for (i = 0; i < fl.length; i++) {
		nm = fl[i];
		if (startsWith(nm, "._") || !isTif(nm) || indexOf(nm, iba1ID) == -1 || indexOf(nm, "Probabilities") != -1) continue;
		base = File.getNameWithoutExtension(nm);
		if (isExcluded(base)) continue;
		sk = substring(nm, 0, indexOf(nm, iba1ID));        // e.g. 07dM_41_IHC_Iba1CD86_s1_
		dapi = findStart(fl, sk, dapiID);
		cd86 = findStart(fl, sk, cd86ID);
		if (dapi == "" || cd86 == "") continue;
		p1 = findContains(iba1ProbList, base);
		p2 = findContains(cd86ProbList, File.getNameWithoutExtension(cd86));
		if (p1 == "" || p2 == "") continue;
		zdir = rawRoot + folders[f] + "Exported data/";
		zip = "";
		if (File.isDirectory(zdir)) {
			zl = getFileList(zdir);
			for (z = 0; z < zl.length; z++) {
				if (endsWith(zl[z], ".zip") && startsWith(zl[z], "RoiSet_" + iba1ID) && indexOf(zl[z], sk) != -1) { zip = zdir + zl[z]; break; }
			}
			if (zip == "") for (z = 0; z < zl.length; z++) {
				if (endsWith(zl[z], ".zip") && startsWith(zl[z], "RoiSet") && indexOf(zl[z], sk) != -1) { zip = zdir + zl[z]; break; }
			}
		}
		if (zip == "") continue;
		candFolder = Array.concat(candFolder, folders[f]);
		candIba1 = Array.concat(candIba1, rawRoot + folders[f] + nm);
		candDapi = Array.concat(candDapi, rawRoot + folders[f] + dapi);
		candCd86 = Array.concat(candCd86, rawRoot + folders[f] + cd86);
		candP1 = Array.concat(candP1, iba1ProbDir + p1);
		candP2 = Array.concat(candP2, cd86ProbDir + p2);
		candZip = Array.concat(candZip, zip);
	}
}
nCand = candFolder.length;
if (nCand == 0) exit("No complete section found (raw Iba1/DAPI/CD86, both probability maps and a saved ROI set).\nCheck folders and channel identifiers.");
print("Complete sections found: " + nCand);

// random order, stratified by group: the group is the start of the animal folder name up to the first "_"
// (07dM, 07dP, 28dM, 28dP, Sham28d). Sections are taken from the groups in turn, one per animal.
order = Array.getSequence(nCand);
order = shuffle(order);
groups = newArray();
for (k = 0; k < nCand; k++) {
	g = candFolder[k]; u = indexOf(g, "_"); if (u > 0) g = substring(g, 0, u);
	if (!inArray(groups, g)) groups = Array.concat(groups, g);
}
Array.sort(groups);
print("Groups: " + String.join(groups, ", "));
chosen = newArray();
used = newArray();
added = true;
while (chosen.length < nSections && added) {
	added = false;
	for (gi = 0; gi < groups.length && chosen.length < nSections; gi++) {
		for (k = 0; k < nCand; k++) {
			c = order[k];
			g = candFolder[c]; u = indexOf(g, "_"); if (u > 0) g = substring(g, 0, u);
			if (g == groups[gi] && !inArray(used, candFolder[c])) {
				chosen = Array.concat(chosen, c); used = Array.concat(used, candFolder[c]); added = true;
				k = nCand;
			}
		}
	}
}
if (chosen.length < nSections) print("Only " + chosen.length + " sections available.");

// ---------------------------------------------------------------- display ranges (set automatically)
// All channels: one range per ROI of each section (black = median of the ROI, white = 99.9th percentile),
//   so that dim regions such as the contralateral cortex stay readable. (A single fixed CD86 range for the
//   whole kit was tried first; weakly CD86-positive cortical microglia then looked negative.)
setBatchMode(true);
MAXR = 50;
NB = 65536;
rLo = newArray(3 * chosen.length * MAXR); rHi = newArray(3 * chosen.length * MAXR);
for (s = 0; s < chosen.length; s++) {
	c = chosen[s];
	paths = newArray(candIba1[c], candDapi[c], candCd86[c]);
	for (ch = 0; ch < 3; ch++) {
		open(paths[ch]);
		t = getTitle();
		if (nSlices > 1) { run("Duplicate...", "title=raw1"); close(t); }
		run("Set Scale...", "distance=0 known=0 unit=pixel");
		if (bitDepth() == 24) run("8-bit");
		nb = 256; if (bitDepth() == 16) nb = NB;
		roiManager("reset"); roiManager("Open", candZip[c]);
		rk = 0;
		for (r = 0; r < roiManager("count"); r++) {
			roiManager("select", r);
			nm = Roi.getName;
			if (!wanted(nm)) continue;
			getHistogram(vals, cnt, nb);
			hp = 0.999;
			ix = (ch * chosen.length + s) * MAXR + rk;
			v1 = pctl(cnt, nb, 0.5); v2 = pctl(cnt, nb, hp);
			rLo[ix] = v1; rHi[ix] = maxOf(v2, v1 + 1);
			rk++;
		}
		close("*");
		roiManager("reset");
	}
	call("java.lang.System.gc");
}
File.append("display_ranges=per ROI and channel, median to 99.9th percentile (T3 Iba1: per crop, median to 99.5th percentile)", key + "settings.txt");

// ---------------------------------------------------------------- process sections
run("Set Measurements...", "area centroid bounding redirect=None decimal=2");
cCrop = 0; cT1 = 0; cT2 = 0;
for (s = 0; s < chosen.length; s++) {
	c = chosen[s];
	sec = "S" + IJ.pad(s + 1, 2);
	print(sec + ": " + File.getName(candIba1[c]));
	File.append(sec + "," + q(candFolder[c]) + "," + q(File.getName(candIba1[c])) + "," + q(File.getName(candDapi[c])) + "," +
		q(File.getName(candCd86[c])) + "," + q(File.getName(candP1[c])) + "," + q(File.getName(candP2[c])) + "," + q(File.getName(candZip[c])), key + "sections.csv");

	// Iba1 mask, exactly as in the published macro
	positiveClass(candP1[c], "mask", tIba1, true);    // also keeps "prob8": the Iba1 probability map before thresholding
	W = getWidth(); H = getHeight();
	roiManager("reset");
	roiManager("Open", candZip[c]);
	nR = roiManager("count");

	// per-section bookkeeping (strings, because macro arrays cannot nest)
	cropCodes = newArray(); cropX = newArray(); cropY = newArray();
	t1Codes = newArray(); t1X = newArray(); t1Y = newArray(); t1Xs = newArray(); t1Ys = newArray();
	t2Codes = newArray(); t2X = newArray(); t2Y = newArray(); t2Xs = newArray(); t2Ys = newArray();
	t2Full = newArray(); t2FullY = newArray(); t2Line = newArray();

	cropReg = newArray(); t1Reg = newArray(); t2Reg = newArray();
	rk = -1;
	for (r = 0; r < nR; r++) {
		selectImage("mask");
		roiManager("select", r);
		region = Roi.getName;
		if (!wanted(region)) continue;
		rk++;
		if (region == "") region = "ROI" + (r + 1);
		region = replace(region, ",", " ");

		// ---- T3 crop, random position fully inside the ROI
		getSelectionBounds(bx, by, bw, bh);
		ok = false;
		for (tr = 0; tr < 2000 && !ok; tr++) {
			x0 = bx + floor(random * maxOf(1, bw - cropSize));
			y0 = by + floor(random * maxOf(1, bh - cropSize));
			e = cropSize - 1;
			ok = selectionContains(x0, y0) && selectionContains(x0 + e, y0) && selectionContains(x0, y0 + e) &&
			     selectionContains(x0 + e, y0 + e) && selectionContains(x0 + cropSize / 2, y0 + cropSize / 2);
		}
		if (!ok) { x0 = bx + maxOf(0, (bw - cropSize) / 2); y0 = by + maxOf(0, (bh - cropSize) / 2); print("  " + region + ": crop does not fit inside ROI, centred on its bounds"); }
		x0 = minOf(maxOf(0, round(x0)), W - cropSize); y0 = minOf(maxOf(0, round(y0)), H - cropSize);
		cCrop++;
		code = "C" + IJ.pad(cCrop, 2);
		cropCodes = Array.concat(cropCodes, code); cropX = Array.concat(cropX, x0); cropY = Array.concat(cropY, y0); cropReg = Array.concat(cropReg, rk);
		File.append(code + "," + sec + "," + q(region) + "," + x0 + "," + y0 + "," + cropSize, key + "crops.csv");

		// crop mask and detections of the published counting and of watershed
		selectImage("mask"); run("Select None");
		makeRectangle(x0, y0, cropSize, cropSize);
		run("Duplicate...", "title=cropmask");
		saveAs("Tiff", key + "masks/" + code + "_Iba1mask.tif"); rename("cropmask");
		// probability crop, so that other thresholds can be scored later without re-running ilastik
		selectImage("prob8"); makeRectangle(x0, y0, cropSize, cropSize);
		run("Duplicate...", "title=probcrop"); saveAs("Tiff", key + "masks/" + code + "_Iba1prob.tif"); close();
		selectImage("prob8"); run("Select None");
		selectImage("cropmask");
		particles("cropmask", minPx, key + "methods/cc/" + code + ".csv");
		selectImage("cropmask"); run("Watershed");
		particles("cropmask", minPx, key + "methods/ws/" + code + ".csv");
		close("cropmask");

		// ---- objects inside the ROI
		selectImage("mask");
		roiManager("select", r);
		run("Analyze Particles...", "size=" + minPx + "-Infinity display clear record");
		nP = nResults;
		pA = newArray(nP); pX = newArray(nP); pY = newArray(nP); pXs = newArray(nP); pYs = newArray(nP);
		for (i = 0; i < nP; i++) {
			pA[i] = getResult("Area", i); pX[i] = getResult("X", i); pY[i] = getResult("Y", i);
			pXs[i] = getResult("XStart", i); pYs[i] = getResult("YStart", i);
		}
		run("Clear Results");
		print("  " + region + ": " + nP + " objects >= " + minPx + " px");

		// T1: any object
		idx = shuffle(Array.getSequence(nP));
		for (k = 0; k < minOf(nT1, nP); k++) {
			i = idx[k];
			cT1++; code = "O" + IJ.pad(cT1, 3);
			tx = clamp(round(pX[i] - tile1 / 2), 0, W - tile1); ty = clamp(round(pY[i] - tile1 / 2), 0, H - tile1);
			outline("mask", pXs[i], pYs[i]);
			t1Codes = Array.concat(t1Codes, code); t1X = Array.concat(t1X, tx); t1Y = Array.concat(t1Y, ty); t1Reg = Array.concat(t1Reg, rk);
			sx = shiftStr(OX, -tx); sy = shiftStr(OY, -ty);   // (user functions must not be nested inside Array.concat)
			t1Xs = Array.concat(t1Xs, sx); t1Ys = Array.concat(t1Ys, sy);
			File.append(code + "," + sec + "," + q(region) + "," + d2(pX[i]) + "," + d2(pY[i]) + "," + pA[i] + "," + tx + "," + ty, key + "objects_T1.csv");
		}
		// T2: objects of at least soma size
		big = newArray();
		for (i = 0; i < nP; i++) if (pA[i] >= somaMinPx) big = Array.concat(big, i);
		big = shuffle(big);
		for (k = 0; k < minOf(nT2, big.length); k++) {
			i = big[k];
			cT2++; code = "P" + IJ.pad(cT2, 3);
			tx = clamp(round(pX[i] - tile2 / 2), 0, W - tile2); ty = clamp(round(pY[i] - tile2 / 2), 0, H - tile2);
			outline("mask", pXs[i], pYs[i]);
			t2Codes = Array.concat(t2Codes, code); t2X = Array.concat(t2X, tx); t2Y = Array.concat(t2Y, ty); t2Reg = Array.concat(t2Reg, rk);
			sx = shiftStr(OX, -tx); sy = shiftStr(OY, -ty);
			t2Xs = Array.concat(t2Xs, sx); t2Ys = Array.concat(t2Ys, sy);
			t2Full = Array.concat(t2Full, OX); t2FullY = Array.concat(t2FullY, OY);
			ln = code + "," + sec + "," + q(region) + "," + d2(pX[i]) + "," + d2(pY[i]) + "," + pA[i];
			t2Line = Array.concat(t2Line, ln);
		}
	}

	close("prob8");
	// ---- CD86 mask: crop masks and pixel overlap of every T2 object (what the published colocalization measures)
	positiveClass(candP2[c], "cd86mask", tCD86, false);
	for (k = 0; k < cropCodes.length; k++) {
		selectImage("cd86mask"); makeRectangle(cropX[k], cropY[k], cropSize, cropSize);
		run("Duplicate...", "title=tmp"); saveAs("Tiff", key + "masks/" + cropCodes[k] + "_CD86mask.tif"); close();
	}
	for (k = 0; k < t2Codes.length; k++) {
		ax = "" + t2Full[k]; ay = "" + t2FullY[k]; ov = overlap(ax, ay);
		File.append(t2Line[k] + "," + ov + "," + t2X[k] + "," + t2Y[k], key + "objects_T2.csv");
	}
	close("cd86mask"); close("mask");
	roiManager("reset");
	call("java.lang.System.gc");

	// ---- raw channels: cut crops and tiles with one display range per channel and section
	chans = newArray("iba1", "dapi", "cd86");
	paths = newArray(candIba1[c], candDapi[c], candCd86[c]);
	for (ch = 0; ch < 3; ch++) {
		open(paths[ch]);
		rawT = getTitle();
		if (nSlices > 1) { run("Duplicate...", "title=raw1"); close(rawT); rawT = "raw1"; }   // first plane only
		run("Set Scale...", "distance=0 known=0 unit=pixel");
		suffix = "_" + chans[ch];
		base = (ch * chosen.length + s) * MAXR;
		if (chans[ch] != "cd86") {
			for (k = 0; k < cropCodes.length; k++) {
				tt = "" + cropCodes[k] + suffix; lo = rLo[base + cropReg[k]]; hi = rHi[base + cropReg[k]];
				cut(rawT, cropX[k], cropY[k], cropSize, tt, lo, hi);
				if (chans[ch] == "iba1") {
					// T3 crops: Iba1 range from the crop itself (median to 99.5th percentile), so dim cortex cells can be counted
					selectImage(tt); nbc = 256; if (bitDepth() == 16) nbc = NB;
					getHistogram(vals, cnt, nbc); v1 = pctl(cnt, nbc, 0.5); v2 = pctl(cnt, nbc, 0.995);
					setMinAndMax(v1, maxOf(v2, v1 + 1));
				}
			}
			for (k = 0; k < t1Codes.length; k++) { tt = "" + t1Codes[k] + suffix; lo = rLo[base + t1Reg[k]]; hi = rHi[base + t1Reg[k]]; cut(rawT, t1X[k], t1Y[k], tile1, tt, lo, hi); }
		}
		for (k = 0; k < t2Codes.length; k++) {
			tt = "" + t2Codes[k] + suffix;
			lo = rLo[base + t2Reg[k]]; hi = rHi[base + t2Reg[k]];
			cut(rawT, t2X[k], t2Y[k], tile2, tt, lo, hi);
		}
		if (chans[ch] == "iba1") {
			// baseline without ilastik: Otsu on the raw Iba1 crop
			for (k = 0; k < cropCodes.length; k++) {
				tt = "" + cropCodes[k] + "_iba1"; selectImage(tt); run("Duplicate...", "title=otsu");
				setAutoThreshold("Otsu dark"); setOption("BlackBackground", true); run("Convert to Mask");
				pth = key + "methods/otsu/" + cropCodes[k] + ".csv"; particles("otsu", minPx, pth); close("otsu");
			}
		}
		close(rawT);
		call("java.lang.System.gc");
	}

	// ---- assemble what the raters see
	for (k = 0; k < cropCodes.length; k++) {
		cc = "" + cropCodes[k]; merge2(cc);
		saveAs("Tiff", rater + "T3/" + cropCodes[k] + ".tif"); close();
	}
	for (k = 0; k < t1Codes.length; k++) {
		cc = "" + t1Codes[k]; merge2(cc);
		ax = "" + t1Xs[k]; ay = "" + t1Ys[k]; addOutline(ax, ay);
		saveAs("Tiff", rater + "T1/" + t1Codes[k] + ".tif"); close();
	}
	for (k = 0; k < t2Codes.length; k++) {
		run("Merge Channels...", "c2=" + t2Codes[k] + "_iba1 c3=" + t2Codes[k] + "_dapi c6=" + t2Codes[k] + "_cd86 create");
		rename(t2Codes[k]);
		ax = "" + t2Xs[k]; ay = "" + t2Ys[k]; addOutline(ax, ay);
		saveAs("Tiff", rater + "T2/" + t2Codes[k] + ".tif"); close();
	}
	run("Close All");
}
setBatchMode(false);

File.saveString(readme(), kit + "rater/README.txt");
print("Done: " + cCrop + " crops (T3), " + cT1 + " objects (T1), " + cT2 + " objects (T2).");
print("Give helpers only the folder: " + rater);
print("Keep the folder 'key' to yourself until scoring.");

// ================================================================= functions
function argVal(a, k) {
	parts = split(a, ";");
	for (i = 0; i < parts.length; i++) { kv = split(parts[i], "="); if (kv.length == 2 && kv[0] == k) return kv[1]; if (kv.length == 1 && kv[0] == k) return ""; }
	return "";
}
function slash(p) { if (p != "" && !endsWith(p, "/") && !endsWith(p, "\\")) p = p + File.separator; return replace(p, "\\\\", "/"); }
function mk(p) { if (!File.isDirectory(p)) File.makeDirectory(p); }
function isTif(n) { n = toLowerCase(n); return endsWith(n, ".tif") || endsWith(n, ".tiff"); }
function isExcluded(n) { for (i = 0; i < excl.length; i++) { e = String.trim(excl[i]); if (e != "" && indexOf(n, e) != -1) return true; } return false; }
function findStart(list, prefix, id) {
	for (j = 0; j < list.length; j++) if (startsWith(list[j], prefix) && indexOf(list[j], id) != -1 && isTif(list[j]) && indexOf(list[j], "Probabilities") == -1) return list[j];
	return "";
}
function findContains(list, s) { for (j = 0; j < list.length; j++) if (indexOf(list[j], s) != -1 && isTif(list[j])) return list[j]; return ""; }
function wanted(nm) {
	if (roiUse.length == 0) return true;
	for (j = 0; j < roiUse.length; j++) if (roiUse[j] == nm || roiUse[j] == "*") return true;
	return false;
}
// bin at which the cumulative histogram reaches fraction p
function pctl(h, nb, p) {
	n = 0; for (b = 0; b < nb; b++) n += h[b];
	cum = 0;
	for (b = 0; b < nb; b++) { cum += h[b]; if (cum >= p * n) return b; }
	return nb - 1;
}
function inArray(a, v) { for (j = 0; j < a.length; j++) if (a[j] == v) return true; return false; }
function shuffle(a) { for (j = a.length - 1; j > 0; j--) { m = floor(random * (j + 1)); t = a[j]; a[j] = a[m]; a[m] = t; } return a; }
function clamp(v, lo, hi) { return minOf(maxOf(v, lo), maxOf(lo, hi)); }
function q(s) { return "\"" + s + "\""; }
function d2(v) { return d2s(v, 2); }
function timestamp() { getDateAndTime(y, mo, dw, d, h, mi, se, ms); return "" + y + "-" + IJ.pad(mo + 1, 2) + "-" + IJ.pad(d, 2) + " " + IJ.pad(h, 2) + ":" + IJ.pad(mi, 2); }

// open a probability map, keep the positive (red) class and binarise it as in the published macro
function positiveClass(path, title, thr, keepProb) {
	open(path);
	t = getTitle();
	if (bitDepth() == 24) {
		run("RGB Stack"); run("Stack to Images");
		close("Blue"); close("Green"); selectImage("Red");
	} else if (nSlices > 1) {
		setSlice(1); run("Duplicate...", "title=Red"); close(t); selectImage("Red");
	}
	rename(title);
	run("Set Scale...", "distance=0 known=0 unit=pixel");
	if (keepProb) { run("Duplicate...", "title=prob8"); selectImage(title); }
	setThreshold(thr, 255);
	setOption("BlackBackground", true);
	run("Convert to Mask");
	rename(title);
}

// centroids of particles >= minimum size, written as CSV (X, Y in pixels)
function particles(img, mn, path) {
	selectImage(img); run("Select None");
	run("Analyze Particles...", "size=" + mn + "-Infinity display clear");
	if (nResults == 0) File.saveString(" ,Area,X,Y\n", path);
	else saveAs("Results", path);
	run("Clear Results");
}

// outline of the particle that contains (xs, ys) in a binary mask; result in globals OX, OY (comma strings)
function outline(img, xs, ys) {
	selectImage(img); run("Select None");
	doWand(xs, ys, 0, "8-connected");
	getSelectionCoordinates(xx, yy);
	OX = String.join(xx, ","); OY = String.join(yy, ",");
	run("Select None");
}
function shiftStr(str, d) {
	a = split(str, ",");
	for (j = 0; j < a.length; j++) a[j] = "" + (parseFloat(a[j]) + d);
	return String.join(a, ",");
}
function toNum(str) { a = split(str, ","); b = newArray(a.length); for (j = 0; j < a.length; j++) b[j] = parseFloat(a[j]); return b; }

// overlap of one Iba1 object with the CD86 mask, computed on a small window: "overlap_px,fraction"
function overlap(xsStr, ysStr) {
	xs = toNum(xsStr); ys = toNum(ysStr);
	x1 = xs[0]; x2 = xs[0]; y1 = ys[0]; y2 = ys[0];
	for (j = 1; j < xs.length; j++) { x1 = minOf(x1, xs[j]); x2 = maxOf(x2, xs[j]); y1 = minOf(y1, ys[j]); y2 = maxOf(y2, ys[j]); }
	bx = floor(x1); by = floor(y1); bw = Math.ceil(x2) - bx + 1; bh = Math.ceil(y2) - by + 1;
	selectImage("mask"); makeRectangle(bx, by, bw, bh); run("Duplicate...", "title=om");
	selectImage("cd86mask"); makeRectangle(bx, by, bw, bh); run("Duplicate...", "title=cm");
	imageCalculator("AND create", "om", "cm"); rename("am");
	for (j = 0; j < xs.length; j++) { xs[j] = xs[j] - bx; ys[j] = ys[j] - by; }
	selectImage("om"); makeSelection("polygon", xs, ys); getStatistics(a1, m1); obj = a1 * m1 / 255;
	selectImage("am"); makeSelection("polygon", xs, ys); getStatistics(a2, m2); ovl = a2 * m2 / 255;
	close("om"); close("cm"); close("am");
	frac = 0; if (obj > 0) frac = ovl / obj;
	return "" + round(ovl) + "," + d2s(frac, 3);
}

// duplicate a square from a raw channel and fix its display range
function cut(src, x, y, size, title, lo, hi) {
	selectImage(src);
	makeRectangle(x, y, size, size);
	run("Duplicate...", "title=" + title);
	setMinAndMax(lo, hi);
	selectImage(src); run("Select None");
}
function merge2(code) {
	run("Merge Channels...", "c2=" + code + "_iba1 c3=" + code + "_dapi create");
	rename(code);
}
function addOutline(xsStr, ysStr) {
	xs = toNum(xsStr); ys = toNum(ysStr);
	makeSelection("polygon", xs, ys);
	Overlay.addSelection("yellow", 1);
	run("Select None");
}
function readme() {
	return "RATER KIT - Iba1 / CD86 validation\n\n" +
	"1. Open Fiji. Plugins > Macros > Run... and choose 01_Rate.ijm.\n" +
	"2. Select this folder, enter your initials, choose a task.\n" +
	"3. You can stop at any time ('Stop, continue later'). Running the macro again continues where you stopped.\n" +
	"4. When all tasks are done, send the folder 'results' back.\n\n" +
	"T1 (~10 min): the yellow line outlines one object found by the software. Is it one cell, a fragment of a cell, several cells merged, or no cell?\n" +
	"T2 (~5 min): is the outlined Iba1+ cell (green) CD86-positive (magenta)?\n" +
	"T3 (~30 min): click every DAPI nucleus (blue) that is clearly surrounded by an Iba1+ cell body (green). Not sure = do not click.\n\n" +
	"Do not discuss images with the other raters before everyone has finished.\n" +
	"You may change brightness (Image > Adjust > Brightness/Contrast) and zoom at any time.\n";
}
