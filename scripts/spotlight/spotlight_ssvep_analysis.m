%% SPOTLIGHT_SSVEP_ANALYSIS  SSVEP / dynamic-CCA analysis for one day of Spotlight-game blocks.
%
% Spotlight (Documentation/Games/Spotlight.md): four flickering grating discs (top-right 19 Hz,
% top-left 29 Hz, bottom-left 17 Hz, bottom-right 31 Hz) for 10 s per trial; a central arrow cues
% one disc or one hemifield (two discs). No neurofeedback. 24 trials per block: 3 per disc and
% 6 per hemifield. Trial start codes 21-24 (single disc) / 31-32 (hemifield), stop 30.
%
% To analyse another day: change cfg.dataDir below and run. The day folder must contain
%   eeg_<game>_p<P>_s<S>_<timestamp>/   BciCore logs (…_signals.csv with ch*_uv + marker, …_config.txt)
%   gameData/                           p<P>_b<B>_spotlight_trialdata.csv (one per block)
% EEG folders are matched to game blocks by their trial-start marker sequences, so folder
% order and names do not matter, and other games' folders are skipped.
%
% Figures (PNG + FIG), per-trial table and a results .mat are written to cfg.outDir.
%
% Plots
%   1. MT power spectrum of the EEG during the stimulus (cfg.specSpan), mean ± SEM across blocks
%   2. MT power spectrum of the dynamic-CCA-projected time series (U_f for every disc frequency f)
%   3. Dynamic CCA score of the disc frequencies, locked to trial start, one figure per trial
%      type, named by the cued frequency (6: 19 Hz, 29 Hz, 17 Hz, 31 Hz, 17 Hz and 29 Hz both
%      (left hemifield), 19 Hz and 31 Hz both (right hemifield)), mean ± SEM across the trials of
%      that type; two subplots compare two frequencies each (cfg.plot.freqPairs: left 17 vs 19 Hz,
%      right 29 vs 31 Hz) on a shared y-axis; cued frequencies are marked in the legend
% Every frequency keeps one colour and line style in all plots (cfg.plot.freqColors / freqStyles).
%   4. Same as 3 for the SSVEP power of the dynamic-CCA projection
%
% Dynamic CCA follows matlab/RT_acquisition_CCA.m (and scripts/leaf/leaf_ssvep_analysis.m): every
% cfg.cca.hopSec, fit hardware-friendly CCA (power iteration) between the last cfg.cca.windowSec
% of EEG (all channels) and sin/cos references of each SSVEP frequency. The score is the canonical
% correlation; the power is the single-frequency multitaper power at f of the window projected on
% the f-weights; the projection U_f is the EEG multiplied by the X-side canonical weights (unit
% norm), each update's weights applied to the newly arrived hop (continuous, causal).

clear; close all; clc;

%% =============================== USER SETTINGS ===============================
here        = fileparts(mfilename('fullpath'));
projectRoot = fileparts(fileparts(here));   % scripts/spotlight -> project root

% ---- Paths (change cfg.dataDir for another day) ----
cfg.dataDir     = fullfile(projectRoot, 'data', '2026-11-27');
cfg.eegPattern  = 'eeg_*';                         % EEG session folders inside dataDir
cfg.gameDir     = fullfile(cfg.dataDir, 'gameData');
cfg.gamePattern = '*_spotlight_trialdata.csv';
[~, dayTag]     = fileparts(cfg.dataDir);
cfg.outDir      = fullfile(projectRoot, 'plots', [dayTag '_spotlight_matlab']);
cfg.chronuxDir  = fullfile(projectRoot, 'Toolbox', 'chronux_2_12', 'chronux_2_12', 'spectral_analysis');

% ---- Recording ----
cfg.fsDefault        = 250;           % used only if the config file has no sampling rate
cfg.channelPattern   = '^ch\d+_uv$'; % EEG columns in _signals.csv
cfg.channels         = [];           % indices into the matched columns; [] = all
cfg.minMarkerSamples = 1;            % ignore marker runs shorter than this (real markers can latch for 1 sample)
cfg.mergeSameCodeSec = 0.4;          % same code re-appearing within this time = one (split) marker

% ---- Event codes (Spotlight defaults, Spotlight.md section 8) ----
cfg.codes.start = [21 22 23 24 31 32];   % TopRight, TopLeft, BottomLeft, BottomRight, LeftHemifield, RightHemifield
cfg.codes.stop  = 30;

% ---- Discs and trial types (patch order 0-3 = quadrant I-IV, as in the game CSVs) ----
cfg.patchNames = {'TopRight', 'TopLeft', 'BottomLeft', 'BottomRight'};
cfg.cueTypes   = {'TopRight', 'TopLeft', 'BottomLeft', 'BottomRight', 'LeftHemifield', 'RightHemifield'};

% ---- Preprocessing (applied to each whole recording before anything else) ----
cfg.pre.highpassHz   = 1;      % Butterworth high-pass (zero phase); [] to skip
cfg.pre.lowpassHz    = 45;     % Butterworth low-pass; [] to skip
cfg.pre.filterOrder  = 4;
cfg.pre.notchHz      = 50;     % line-noise band-stop centre; [] to skip
cfg.pre.notchWidthHz = 2;      % total width of the band-stop
cfg.pre.car          = true;   % common-average re-reference (RT script: demean_reref)

% ---- EEG used for the spectra (plots 1-2) ----
cfg.specSpan       = 'stimulus';  % 'stimulus' = epochs inside each trial (start -> stop) only;
                                  % 'session'  = first trial start to last trial stop (ITIs included);
                                  % 'file'     = whole file
cfg.specStopTolSec = 0.05;        % 'stimulus': an epoch may end this far past the stop marker (EEG
                                  % start->stop is 9.98-10 s from clock drift, so 2 x 5 s epochs fit)

% ---- Multitaper spectra (chronux) ----
cfg.epochLenSec = 5;          % epoch length for the spectra
cfg.artifactUv  = 200;        % drop epochs whose max |preprocessed EEG| exceeds this (Inf = keep all)
cfg.mt.tapers   = [1 1];      % [TW K]
cfg.mt.pad      = 0;
cfg.mt.fpass    = [1 45];

% ---- SSVEP frequencies ----
cfg.ssvepHz = [];             % [] = taken from the game files (FreqTopRightHz ... FreqBottomRightHz),
                              % in cfg.patchNames order

% ---- Dynamic CCA (as in RT_acquisition_CCA.m) ----
cfg.cca.windowSec   = 1;      % analysis window
cfg.cca.hopSec      = 0.1;    % update interval
cfg.cca.nHarmonics  = 1;      % sin/cos pairs per frequency
cfg.cca.nPowerIters = 8;      % power iterations (RT script uses 8)
cfg.cca.regX        = 1e-6;   % ridge on Cxx, relative to mean channel power (needed: CAR makes Cxx singular)
cfg.cca.regY        = 1e-8;   % ridge on Cyy
cfg.cca.powerInDb   = true;   % plot 4 in dB (10*log10 of µV²/Hz)

% ---- Trial-start-locked analysis (plots 3-4) ----
cfg.lock.windowSec = [-2 12];  % time around trial start (s); trials last 10 s, then 2 s score + 3 s ITI
cfg.lock.maskMode  = 'none';   % 'none'    : keep everything (the default window does not reach the
                               %             previous or next trial's stimulus, 15 s apart)
                               % 'endpoint': keep updates whose time lies inside the trial
                               % 'window'  : keep only updates whose whole CCA window is inside
cfg.lock.minTrials = 2;        % blank time points with fewer trials than this
cfg.trialMeanSec   = [1 10];   % trials.csv: mean score / power over updates whose time from trial
                               % start lies in this range (the first full window ends at 1 s)

% ---- Plot appearance ----
cfg.plot.specFreqLim   = [5 40];  % x-limits of the spectra (Hz)
cfg.plot.specYLim      = [];      % [] = automatic
cfg.plot.specInDb      = true;
cfg.plot.scoreYLim     = [];      % plot 3; [] = automatic
cfg.plot.powerYLim     = [];      % plot 4; [] = automatic
cfg.plot.sameYLim      = true;    % automatic limits shared by the six figures of plot 3 (and of plot 4)
cfg.plot.colEEG        = [0.20 0.20 0.20];
cfg.plot.freqColors    = [0.00 0.45 0.70; 0.84 0.37 0.00; 0.00 0.62 0.45; 0.80 0.47 0.74];  % per disc, patchNames order
cfg.plot.freqStyles    = {'-', '-', '-', '-'};  % line style per disc, patchNames order (same in every plot)
cfg.plot.freqPairs     = {[17 19], [29 31]};    % plots 3-4: one subplot per entry (Hz), left to right
cfg.plot.alpha         = 0.20;    % SEM shading
cfg.plot.theme         = 'light'; % 'light' or 'dark' (R2025a+ follows the desktop theme otherwise)
cfg.plot.formats       = {'png', 'fig'};
cfg.plot.dpi           = 300;     % 600 dpi clipped tick labels lying beyond ~3700 px (R2026a raster export)
%% =============================================================================

if ~exist(cfg.chronuxDir, 'dir'), error('Chronux not found at %s', cfg.chronuxDir); end
addpath(genpath(cfg.chronuxDir));
if ~exist(cfg.outDir, 'dir'), mkdir(cfg.outDir); end

%% ----------------------------- Load game files ------------------------------
gameRuns = load_game_runs(cfg);
fprintf('Found %d game run(s) in %s\n', numel(gameRuns), cfg.gameDir);
freqCols = strcat('Freq', cfg.patchNames, 'Hz');
if isempty(cfg.ssvepHz)
    allF = [];
    for g = 1:numel(gameRuns), allF = [allF; gameRuns(g).T{:, freqCols}]; end %#ok<AGROW>
    allF = round(allF * 1000) / 1000;
    if any(any(allF ~= allF(1, :))), error('Disc frequencies differ between trials; set cfg.ssvepHz'); end
    cfg.ssvepHz = allF(1, :);
end
nF = numel(cfg.ssvepHz);
if nF ~= numel(cfg.patchNames), error('cfg.ssvepHz needs one frequency per disc (%d)', numel(cfg.patchNames)); end
fprintf('SSVEP frequencies: %s Hz (%s)\n', mat2str(cfg.ssvepHz), strjoin(cfg.patchNames, ', '));

%% --------------------- Load, preprocess and pair EEG blocks -----------------
eegDirs = list_dir(cfg.dataDir, cfg.eegPattern);
eegDirs = eegDirs([eegDirs.isdir]);
if isempty(eegDirs), error('No EEG folders matching %s in %s', cfg.eegPattern, cfg.dataDir); end

blocks = struct([]);
for d = 1:numel(eegDirs)
    folder = fullfile(eegDirs(d).folder, eegDirs(d).name);
    sigFile = list_dir(folder, '*_signals.csv');
    if isempty(sigFile), warning('No _signals.csv in %s, skipped', folder); continue; end
    fs = read_fs(folder, cfg.fsDefault);
    [X, marker, chanNames] = read_signals(fullfile(folder, sigFile(1).name), cfg);
    ev     = marker_events(marker, cfg.minMarkerSamples, round(cfg.mergeSameCodeSec * fs));
    trials = segment_trials(ev, cfg.codes);
    [g, nPair] = match_game_run(trials, gameRuns);
    if isempty(g)
        warning('%s: no game run has the same trial-start marker sequence, skipped', eegDirs(d).name);
        continue;
    end
    trials = trials(1:nPair);
    T = gameRuns(g).T(1:nPair, :);
    check_pairing(trials, T, fs, eegDirs(d).name);

    Xp = preprocess(X, fs, cfg.pre);
    if any(~isfinite(Xp(:)))
        error('%s: %d non-finite samples after preprocessing (raw non-finite: %d)', eegDirs(d).name, ...
            nnz(~isfinite(Xp)), nnz(~isfinite(X)));
    end

    b = numel(blocks) + 1;
    blocks(b).name      = eegDirs(d).name;
    blocks(b).blockNum  = gameRuns(g).block;
    blocks(b).gameFile  = gameRuns(g).file;
    blocks(b).fs        = fs;
    blocks(b).chanNames = chanNames;
    blocks(b).X         = Xp;
    blocks(b).trials    = trials;
    blocks(b).T         = T;
    fprintf('%s -> block %d (%s): %d samples, %d channels, %d trials\n', blocks(b).name, ...
        blocks(b).blockNum, gameRuns(g).file, size(Xp, 1), size(Xp, 2), nPair);
end
if isempty(blocks), error('No EEG folder could be paired with a game file.'); end
[~, order] = sort([blocks.blockNum]);
blocks = blocks(order);
nB = numel(blocks);
fs = blocks(1).fs;
if any([blocks.fs] ~= fs), error('Blocks have different sampling rates.'); end

%% ---------------------------- Dynamic CCA ----------------------------------
W = round(cfg.cca.windowSec * fs);
H = round(cfg.cca.hopSec * fs);
Y = cell(1, nF); CyyInv = cell(1, nF);
for k = 1:nF, [Y{k}, CyyInv{k}] = reference_terms(cfg.ssvepHz(k), W, fs, cfg.cca.nHarmonics, cfg.cca.regY); end
taperKernel = mt_kernels(cfg.ssvepHz, W, fs, cfg.mt.tapers);   % for single-frequency MT power

for b = 1:nB
    fprintf('Dynamic CCA, block %d ...\n', blocks(b).blockNum);
    [blocks(b).score, blocks(b).power, blocks(b).U, blocks(b).updSample] = ...
        dynamic_cca(blocks(b).X, Y, CyyInv, taperKernel, W, H, cfg.cca);
    fprintf('  %d updates; median score %s; projected samples %d of %d\n', numel(blocks(b).updSample), ...
        mat2str(median(blocks(b).score, 1), 3), nnz(~isnan(blocks(b).U(:, 1))), size(blocks(b).U, 1));
end

%% ------------------------- Plot 1-2: spectra --------------------------------
specEEG = []; specU = [];
E = round(cfg.epochLenSec * fs);
for b = 1:nB
    starts = epoch_starts(blocks(b), cfg.specSpan, E, round(cfg.specStopTolSec * fs));
    nEp = numel(starts);
    if nEp < 1, error('Block %d has no complete %g s epoch.', blocks(b).blockNum, cfg.epochLenSec); end
    idx = starts(:)' + (0:E-1)';                      % E x nEp sample indices
    Xs = reshape(blocks(b).X(idx(:), :), E, nEp, []);
    Us = reshape(blocks(b).U(idx(:), :), E, nEp, []);
    epMax = max(max(abs(Xs), [], 1), [], 3);
    good = epMax(:)' <= cfg.artifactUv & ~any(isnan(Us(:, :, 1)), 1);
    blocks(b).nEpochs = [nEp, nnz(good)];
    fprintf('Block %d spectra: %d of %d epochs kept\n', blocks(b).blockNum, nnz(good), nEp);
    if ~any(good), error('Block %d: every epoch exceeds cfg.artifactUv.', blocks(b).blockNum); end

    params = struct('tapers', cfg.mt.tapers, 'pad', cfg.mt.pad, 'Fs', fs, 'fpass', cfg.mt.fpass, 'trialave', 1);
    Sch = [];
    for c = 1:size(Xs, 3)
        [S, f] = mtspectrumc(Xs(:, good, c), params);
        Sch(:, c) = S; %#ok<SAGROW>
    end
    specEEG(:, b) = mean(Sch, 2); %#ok<SAGROW>
    for k = 1:nF
        specU(:, b, k) = mtspectrumc(Us(:, good, k), params); %#ok<SAGROW>
    end
end
fSpec = f(:);

fig1 = figure('Name', 'EEG spectrum', 'Color', 'w', 'Position', [80 80 760 480]);
hold on;
plot_shaded(fSpec, to_db(specEEG, cfg.plot.specInDb), cfg.plot.colEEG, cfg.plot.alpha, 'EEG (mean of channels)');
format_spectrum(cfg, sprintf('EEG power spectrum, %s epochs (%d blocks, mean \\pm SEM across blocks)', ...
    cfg.specSpan, nB));
save_fig(fig1, fullfile(cfg.outDir, '1_session_spectrum'), cfg.plot);

fig2 = figure('Name', 'CCA projected spectrum', 'Color', 'w', 'Position', [100 100 760 480]);
hold on;
for k = 1:nF
    h = plot_shaded(fSpec, to_db(specU(:, :, k), cfg.plot.specInDb), cfg.plot.freqColors(k, :), cfg.plot.alpha, ...
        sprintf('U_{%g Hz} (CCA weights for %g Hz)', cfg.ssvepHz(k), cfg.ssvepHz(k)));
    h.LineStyle = cfg.plot.freqStyles{k};
end
format_spectrum(cfg, {sprintf('Dynamic-CCA projected spectrum, %s epochs', cfg.specSpan), ...
    sprintf('(%g s window, %g ms updates; mean \\pm SEM across %d blocks)', cfg.cca.windowSec, 1000 * cfg.cca.hopSec, nB)});
save_fig(fig2, fullfile(cfg.outDir, '2_cca_projected_spectrum'), cfg.plot);

%% ---------------- Plot 3-4: trial-start-locked time series per trial type ---
tLock = (cfg.lock.windowSec(1):cfg.cca.hopSec:cfg.lock.windowSec(2))';
nC = numel(cfg.cueTypes);
lockScore = repmat({zeros(numel(tLock), nF, 0)}, 1, nC);   % per trial type: time x disc x trials
lockPower = lockScore; trialRows = {};
trialLen = [];
for b = 1:nB
    tr = blocks(b).trials; T = blocks(b).T;
    tUpd = blocks(b).updSample;
    for j = 1:numel(tr)
        c = find(strcmp(cfg.cueTypes, strtrim(T.CueType(j))));
        if isempty(c), error('Unknown CueType "%s" (block %d, trial %d)', T.CueType(j), blocks(b).blockNum, j); end
        cued = cued_mask(T.CuedPatches(j), cfg.patchNames);
        rel = (tUpd - tr(j).start) / fs;
        keep = mask_updates(tUpd, tr(j), W, cfg.lock.maskMode);
        sc = blocks(b).score; pw = blocks(b).power;
        sc(~keep, :) = NaN; pw(~keep, :) = NaN;
        sel = rel >= tLock(1) - 1 & rel <= tLock(end) + 1;
        lockScore{c}(:, :, end+1) = interp1(rel(sel), sc(sel, :), tLock, 'linear', NaN);
        lockPower{c}(:, :, end+1) = interp1(rel(sel), pw(sel, :), tLock, 'linear', NaN);
        trialLen(end+1) = (tr(j).stop - tr(j).start) / fs; %#ok<SAGROW>

        inMean = rel >= cfg.trialMeanSec(1) & rel <= cfg.trialMeanSec(2) & tUpd <= tr(j).stop;
        trialRows(end+1, :) = [{blocks(b).blockNum, T.TrialNumber(j), cfg.cueTypes{c}, char(T.CuedPatches(j)), ...
            T.Targets(j), T.Hits(j), T.Misses(j), T.FalseAlarms(j), T.Anticipations(j), T.MeanHitRtSec(j)}, ...
            num2cell(mean(blocks(b).score(inMean, :), 1)), num2cell(to_db(mean(blocks(b).power(inMean, :), 1), ...
            cfg.cca.powerInDb)), num2cell(cued)]; %#ok<SAGROW>
    end
end
lockN = zeros(numel(tLock), nC);
for c = 1:nC
    lockN(:, c) = sum(~isnan(lockScore{c}(:, 1, :)), 3);
    lockScore{c}(lockN(:, c) < cfg.lock.minTrials, :, :) = NaN;
    lockPower{c}(lockN(:, c) < cfg.lock.minTrials, :, :) = NaN;
end
if cfg.cca.powerInDb, lockPowerPlot = cellfun(@(x) 10 * log10(x), lockPower, 'UniformOutput', false); powUnit = 'dB (µV^2/Hz)';
else, lockPowerPlot = lockPower; powUnit = 'µV^2/Hz'; end
cuedPerType = cell(1, nC);
cueLabel = cell(1, nC); cueTag = cell(1, nC);   % trial types named by cued frequency: '19 Hz', '17 Hz and 29 Hz both'
for c = 1:nC
    cuedPerType{c} = cued_mask(cue_patches(cfg.cueTypes{c}), cfg.patchNames);
    [cueLabel{c}, cueTag{c}] = cue_label(cfg.ssvepHz(cuedPerType{c}));
end

scoreYLim = cfg.plot.scoreYLim; powerYLim = cfg.plot.powerYLim;
if cfg.plot.sameYLim && isempty(scoreYLim), scoreYLim = common_ylim(lockScore); end
if cfg.plot.sameYLim && isempty(powerYLim), powerYLim = common_ylim(lockPowerPlot); end
meanTrialLen = mean(trialLen);
for c = 1:nC
    nTr = size(lockScore{c}, 3);
    if nTr == 0, warning('No %s cued trials, plots skipped', cueLabel{c}); continue; end
    fig = figure('Name', ['CCA score ' cueLabel{c}], 'Color', 'w', 'Position', [120 + 20*c, 120, 1300, 480]);
    plot_locked(fig, tLock, lockScore{c}, cuedPerType{c}, meanTrialLen, cfg, 'CCA score (canonical correlation)', scoreYLim, ...
        sprintf('Dynamic CCA score, %s cued (%d trials, mean \\pm SEM)', cueLabel{c}, nTr));
    save_fig(fig, fullfile(cfg.outDir, sprintf('3_cca_score_%d_%s', c, cueTag{c})), cfg.plot);

    fig = figure('Name', ['SSVEP power ' cueLabel{c}], 'Color', 'w', 'Position', [140 + 20*c, 140, 1300, 480]);
    plot_locked(fig, tLock, lockPowerPlot{c}, cuedPerType{c}, meanTrialLen, cfg, ['SSVEP power of CCA projection, ' powUnit], ...
        powerYLim, sprintf('SSVEP power (MT [%g %g], %g s window), %s cued (%d trials, mean \\pm SEM)', ...
        cfg.mt.tapers, cfg.cca.windowSec, cueLabel{c}, nTr));
    save_fig(fig, fullfile(cfg.outDir, sprintf('4_ssvep_power_%d_%s', c, cueTag{c})), cfg.plot);
end

%% ------------------------------- Save & report ------------------------------
trialTable = cell2table(trialRows, 'VariableNames', [{'Block', 'TrialNumber', 'CueType', 'CuedPatches', ...
    'Targets', 'Hits', 'Misses', 'FalseAlarms', 'Anticipations', 'MeanHitRtSec'}, ...
    strcat('Score', cfg.patchNames), strcat('Power', cfg.patchNames), strcat('Cued', cfg.patchNames)]);
writetable(trialTable, fullfile(cfg.outDir, 'trials.csv'));
results = struct('cfg', cfg, 'fSpec', fSpec, 'specEEG', specEEG, 'specU', specU, 'tLock', tLock, ...
    'cueTypes', {cfg.cueTypes}, 'lockScore', {lockScore}, 'lockPower', {lockPower}, 'lockN', lockN, ...
    'trialTable', trialTable, 'blockInfo', rmfield(blocks, {'X', 'U', 'score', 'power'}));
save(fullfile(cfg.outDir, 'results.mat'), '-struct', 'results', '-v7.3');

fprintf('\n=== Summary (%s) ===\n', dayTag);
fprintf('Mean over %g-%g s of each trial, per disc (%s); cued discs marked *.\n', cfg.trialMeanSec, ...
    strjoin(string(cfg.patchNames) + " " + string(cfg.ssvepHz) + " Hz", ', '));
if cfg.cca.powerInDb, pwUnit = 'dB'; else, pwUnit = 'µV²/Hz'; end
fprintf('%-22s %6s   %-32s   %s\n', 'Cued', 'trials', 'CCA score', ['SSVEP power (' pwUnit ')']);
for c = 1:nC
    s = strcmp(trialTable.CueType, cfg.cueTypes{c});
    sc = mean(trialTable{s, strcat('Score', cfg.patchNames)}, 1);
    pw = mean(trialTable{s, strcat('Power', cfg.patchNames)}, 1);
    mk = repmat(' ', 1, nF); mk(cuedPerType{c}) = '*';
    scTxt = ''; pwTxt = '';
    for k = 1:nF
        scTxt = [scTxt sprintf('%6.3f%s ', sc(k), mk(k))]; %#ok<AGROW>
        pwTxt = [pwTxt sprintf('%7.2f%s ', pw(k), mk(k))]; %#ok<AGROW>
    end
    fprintf('%-22s %6d   %-32s   %s\n', cueLabel{c}, nnz(s), scTxt, pwTxt);
end
fprintf('Hits / targets: %d / %d; false alarms %d; anticipations %d\n', sum(trialTable.Hits), ...
    sum(trialTable.Targets), sum(trialTable.FalseAlarms), sum(trialTable.Anticipations));
fprintf('Outputs written to %s\n', cfg.outDir);


%% ============================== LOCAL FUNCTIONS ===============================

function runs = load_game_runs(cfg)
% Every trialdata file, split into runs where TrialNumber restarts (files append across runs).
files = list_dir(cfg.gameDir, cfg.gamePattern);
if isempty(files), error('No game files matching %s in %s', cfg.gamePattern, cfg.gameDir); end
runs = struct('file', {}, 'block', {}, 'run', {}, 'T', {});
for i = 1:numel(files)
    opts = detectImportOptions(fullfile(files(i).folder, files(i).name), 'VariableNamingRule', 'preserve');
    opts = setvartype(opts, {'Participant', 'Session', 'CueType', 'CuedPatches', 'RefreshHz'}, 'string');
    T = readtable(fullfile(files(i).folder, files(i).name), opts);
    if ~ismember('Anticipations', T.Properties.VariableNames)   % schema 1 files
        T.Anticipations = zeros(height(T), 1);
    end
    tok = regexp(files(i).name, '_b(\d+)_', 'tokens', 'once');
    if isempty(tok), blockNum = i; else, blockNum = str2double(tok{1}); end
    starts = [1; find(diff(T.TrialNumber) <= 0) + 1];
    edges = [starts; height(T) + 1];
    for r = 1:numel(starts)
        runs(end+1) = struct('file', files(i).name, 'block', blockNum, 'run', r, ...
            'T', T(edges(r):edges(r+1)-1, :)); %#ok<AGROW>
    end
end
end

function fs = read_fs(folder, fsDefault)
fs = fsDefault;
cf = list_dir(folder, '*_config.txt');
if isempty(cf), return; end
txt = fileread(fullfile(folder, cf(1).name));
tok = regexp(txt, 'Sampling Rate[^:]*:\s*([\d.]+)', 'tokens', 'once');
if ~isempty(tok), fs = str2double(tok{1}); end
end

function [X, marker, chanNames] = read_signals(file, cfg)
opts = detectImportOptions(file, 'VariableNamingRule', 'preserve');
names = opts.VariableNames;
names = strrep(names, char(65279), '');            % strip a UTF-8 BOM if present
opts.VariableNames = names;
isCh = ~cellfun(@isempty, regexp(names, cfg.channelPattern, 'once'));
chanNames = names(isCh);
if ~isempty(cfg.channels), chanNames = chanNames(cfg.channels); end
opts.SelectedVariableNames = [chanNames, {'marker'}];
opts = setvartype(opts, opts.SelectedVariableNames, 'double');
M = readmatrix(file, opts);
X = M(:, 1:end-1);
marker = M(:, end);
marker(isnan(marker)) = 0;
X = fillmissing(X, 'linear', 1, 'EndValues', 'nearest');
end

function ev = marker_events(marker, minLen, mergeSamples)
% Onsets of latched marker codes: one event per run of a non-zero code.
chg = [true; diff(marker) ~= 0];
idx = find(chg);
len = diff([idx; numel(marker) + 1]);
code = marker(idx);
keep = code ~= 0 & len >= minLen;
idx = idx(keep); code = code(keep);
dup = [false(min(numel(idx), 1), 1); diff(code) == 0 & diff(idx) <= mergeSamples];   % a glitch split one latched run
ev.sample = idx(~dup); ev.code = code(~dup);
end

function trials = segment_trials(ev, codes)
% Start ... 30. Red-letter (51/52) and response (41/42/43) markers in between are not used here.
% Starts without a following 30 before the next start (aborted trials) are dropped.
iS = find(ismember(ev.code, codes.start));
trials = struct('startCode', {}, 'start', {}, 'stop', {});
for j = 1:numel(iS)
    if j < numel(iS), last = iS(j+1) - 1; else, last = numel(ev.code); end
    seg = iS(j)+1:last;
    s = seg(find(ev.code(seg) == codes.stop, 1));
    if isempty(s), continue; end
    trials(end+1) = struct('startCode', ev.code(iS(j)), 'start', ev.sample(iS(j)), 'stop', ev.sample(s)); %#ok<AGROW>
end
end

function [g, n] = match_game_run(trials, runs)
% Game run whose CueCode sequence equals the EEG start codes (EEG may have extra aborted trials).
g = []; n = 0;
eegCodes = [trials.startCode]';
for i = 1:numel(runs)
    gc = runs(i).T.CueCode;
    m = min(numel(gc), numel(eegCodes));
    if m > 0 && isequal(gc(1:m), eegCodes(1:m)) && m >= 0.9 * numel(gc) && m > n
        g = i; n = m;
    end
end
end

function check_pairing(trials, T, fs, name)
dEEG = ([trials.stop]' - [trials.start]') / fs;
dCSV = T.ActualTrialSec;
res = abs(dEEG - dCSV);
fprintf('%s: start->stop EEG %.3f-%.3f s, game %.3f-%.3f s, max |difference| = %.0f ms\n', name, ...
    min(dEEG), max(dEEG), min(dCSV), max(dCSV), 1000 * max(res));
if max(res) > 0.1
    warning('%s: EEG and game timing differ by more than 100 ms; check pairing', name);
end
changed = contains(T.RefreshHz, 'changed');
if any(changed), warning('%s: display rate changed during %d trial(s)', name, nnz(changed)); end
end

function Xp = preprocess(X, fs, p)
Xp = X - mean(X, 1);
if ~isempty(p.highpassHz)
    [b, a] = butter(p.filterOrder, p.highpassHz / (fs/2), 'high');
    Xp = filtfilt(b, a, Xp);
end
if ~isempty(p.lowpassHz)
    [b, a] = butter(p.filterOrder, p.lowpassHz / (fs/2), 'low');
    Xp = filtfilt(b, a, Xp);
end
if ~isempty(p.notchHz) && p.notchHz + p.notchWidthHz/2 < fs/2
    [b, a] = butter(2, (p.notchHz + [-1 1] * p.notchWidthHz/2) / (fs/2), 'stop');
    Xp = filtfilt(b, a, Xp);
end
if p.car
    Xp = Xp - mean(Xp, 2);
end
end

function [Y, CyyInv] = reference_terms(freq, n, fs, nHarm, reg)
t = (0:n-1)' / fs;
Y = zeros(n, 2 * nHarm);
for h = 1:nHarm
    Y(:, 2*h-1) = sin(2*pi*freq*h*t);
    Y(:, 2*h)   = cos(2*pi*freq*h*t);
end
Y = Y - mean(Y, 1);
CyyInv = inv(Y' * Y + reg * eye(2 * nHarm));
end

function K = mt_kernels(freqs, n, fs, tapers)
% Chronux-normalised single-frequency multitaper kernels: S = mean_k |sum(u .* K(:,k,f))|^2
h = dpss(n, tapers(1), tapers(2)) * sqrt(fs);
t = (0:n-1)' / fs;
K = zeros(n, tapers(2), numel(freqs));
for i = 1:numel(freqs)
    K(:, :, i) = h .* exp(-2i*pi*freqs(i)*t) / fs;
end
end

function [score, power, U, updSample] = dynamic_cca(X, Y, CyyInv, K, W, H, c)
% Every H samples: HW-CCA on the last W samples for each frequency.
%   score(k,f) canonical correlation; power(k,f) MT power at f of the window projected on the
%   f-weights; U(:,f) causal projection (each update's weights applied to the newly arrived hop).
[N, C] = size(X);
nF = numel(Y);
updSample = (W:H:N)';
nU = numel(updSample);
score = zeros(nU, nF); power = zeros(nU, nF);
U = nan(N, nF);
wPrev = zeros(C, nF);
for u = 1:nU
    e = updSample(u);
    Xw = X(e-W+1:e, :);
    mu = mean(Xw, 1);
    Xw = Xw - mu;
    Cxx = Xw' * Xw;
    Cxx = Cxx + c.regX * trace(Cxx) / C * eye(C);
    if u == 1, newIdx = 1:e; else, newIdx = updSample(u-1)+1:e; end
    for f = 1:nF
        Cxy = Xw' * Y{f};
        M = Cxx \ (Cxy * CyyInv{f} * Cxy');
        % RT script starts from ones/sqrt(C); after CAR that vector is the null direction
        % (channels sum to 0, so M*ones = 0). Start from a fixed zero-mean ramp instead.
        v = (1:C)' - (C + 1) / 2;
        v = v / norm(v);
        ok = all(isfinite(M(:)));
        for it = 1:c.nPowerIters * ok
            v = M * v;
            nv = norm(v);
            if ~(nv >= 1e-12), ok = false; break; end
            v = v / nv;
        end
        if ~ok, score(u, f) = 0; power(u, f) = NaN; continue; end
        if wPrev(:, f)' * v < 0, v = -v; end      % keep a consistent sign across updates
        wPrev(:, f) = v;
        score(u, f) = sqrt(max(v' * M * v, 0));
        proj = Xw * v;
        power(u, f) = mean(abs(sum(proj .* K(:, :, f), 1)).^2);
        U(newIdx, f) = (X(newIdx, :) - mu) * v;
    end
end
end

function starts = epoch_starts(blk, mode, E, tol)
% First sample of every spectral epoch of length E; epochs start after the first full CCA window.
first = find(~isnan(blk.U(:, 1)), 1);
switch mode
    case 'stimulus'
        starts = [];
        for j = 1:numel(blk.trials)
            s0 = max(blk.trials(j).start, first);
            n = floor((blk.trials(j).stop - s0 + tol) / E);
            starts = [starts, s0 + (0:n-1) * E]; %#ok<AGROW>
        end
    case 'session'
        s0 = max(blk.trials(1).start, first);
        starts = s0 + (0:floor((blk.trials(end).stop - s0 + 1) / E) - 1) * E;
    case 'file'
        starts = first + (0:floor((size(blk.X, 1) - first + 1) / E) - 1) * E;
    otherwise, error('cfg.specSpan must be ''stimulus'', ''session'' or ''file''');
end
starts = starts(starts + E - 1 <= size(blk.X, 1));
end

function m = cued_mask(cuedPatches, patchNames)
% 'TopLeft+BottomLeft' -> logical mask in patchNames order.
m = ismember(patchNames, strsplit(strtrim(char(cuedPatches)), '+'));
if ~any(m), error('No known disc in CuedPatches "%s"', cuedPatches); end
end

function p = cue_patches(cueType)
% Cued discs of a trial type (Spotlight.md section 5.1), in the CuedPatches format.
switch cueType
    case 'LeftHemifield',  p = 'TopLeft+BottomLeft';
    case 'RightHemifield', p = 'TopRight+BottomRight';
    otherwise,             p = cueType;
end
end

function [label, tag] = cue_label(hz)
% Cued frequencies -> plot label and file-name tag: '19 Hz' / '19Hz', '17 Hz and 29 Hz both' / '17Hz_29Hz_both'.
hz = sort(hz);
if isscalar(hz)
    label = sprintf('%g Hz', hz); tag = sprintf('%gHz', hz);
else
    label = [strjoin(compose('%g Hz', hz), ' and '), ' both'];
    tag = [strjoin(compose('%gHz', hz), '_'), '_both'];
end
end

function keep = mask_updates(tUpd, tr, W, mode)
switch mode
    case 'endpoint', keep = tUpd >= tr.start & tUpd <= tr.stop;
    case 'window',   keep = tUpd - W + 1 >= tr.start & tUpd <= tr.stop;
    case 'none',     keep = true(size(tUpd));
    otherwise, error('cfg.lock.maskMode must be ''endpoint'', ''window'' or ''none''');
end
end

function y = to_db(x, inDb)
if inDb, y = 10 * log10(x); else, y = x; end
end

function h = plot_shaded(x, Ymat, col, alpha, label)
% Mean ± SEM across columns (NaNs ignored).
m = mean(Ymat, 2, 'omitnan');
n = sum(~isnan(Ymat), 2);
s = std(Ymat, 0, 2, 'omitnan') ./ sqrt(n);
ok = ~isnan(m) & ~isnan(s);
x = x(:);
fill([x(ok); flipud(x(ok))], [m(ok) - s(ok); flipud(m(ok) + s(ok))], col, ...
    'FaceAlpha', alpha, 'EdgeColor', 'none', 'HandleVisibility', 'off');
h = plot(x, m, 'Color', col, 'LineWidth', 1.6, 'DisplayName', label);
end

function format_spectrum(cfg, ttl)
xlim(cfg.plot.specFreqLim);
if ~isempty(cfg.plot.specYLim), ylim(cfg.plot.specYLim); end
yl = ylim;
for k = 1:numel(cfg.ssvepHz)
    xline(cfg.ssvepHz(k), ':', sprintf('%g Hz', cfg.ssvepHz(k)), 'Color', cfg.plot.freqColors(k, :), ...
        'HandleVisibility', 'off', 'LabelVerticalAlignment', 'bottom');
end
ylim(yl);
xlabel('Frequency (Hz)');
if cfg.plot.specInDb, ylabel('PSD (dB re 1 µV^2/Hz)'); else, ylabel('PSD (µV^2/Hz)'); end
title(ttl, 'FontWeight', 'normal');
legend('Location', 'northeast'); grid on; box off;
end

function plot_locked(fig, t, D, cued, trialLen, cfg, yl, ylimits, ttl)
% D: time x disc x trials. One subplot per cfg.plot.freqPairs entry, one line (mean ± SEM across
% trials) per frequency of that pair; both subplots share the y-axis.
pairs = cfg.plot.freqPairs;
tl = tiledlayout(fig, 1, numel(pairs), 'TileSpacing', 'compact', 'Padding', 'compact');
tt = title(tl, ttl); tt.FontWeight = 'normal';
ax = gobjects(1, numel(pairs));
for p = 1:numel(pairs)
    ax(p) = nexttile(tl); hold(ax(p), 'on');
    for hz = pairs{p}(:)'
        k = find(abs(cfg.ssvepHz - hz) < 1e-6, 1);
        if isempty(k), error('cfg.plot.freqPairs: %g Hz is not an SSVEP frequency', hz); end
        if cued(k), tag = 'cued'; else, tag = 'uncued'; end
        h = plot_shaded(t, squeeze(D(:, k, :)), cfg.plot.freqColors(k, :), cfg.plot.alpha, ...
            sprintf('%g Hz (%s)', cfg.ssvepHz(k), tag));
        h.LineStyle = cfg.plot.freqStyles{k};
    end
    xline(0, 'k--', 'trial start', 'HandleVisibility', 'off', 'LabelVerticalAlignment', 'bottom');
    xline(trialLen, 'k--', 'trial end', 'HandleVisibility', 'off', 'LabelVerticalAlignment', 'bottom');
    xlim(t([1 end]));
    xlabel('Time from trial start (s)');
    if p == 1, ylabel(yl); end
    title(strjoin(compose('%g Hz', pairs{p}), ' vs '), 'FontWeight', 'normal');
    legend('Location', 'southoutside', 'Orientation', 'horizontal'); grid on; box off;
end
linkaxes(ax, 'y');
if ~isempty(ylimits), ylim(ax(1), ylimits); end
end

function yl = common_ylim(D)
% Range of mean ± SEM over every cell of D (each time x disc x trials), with a small margin.
lo = Inf; hi = -Inf;
for c = 1:numel(D)
    if isempty(D{c}), continue; end
    m = mean(D{c}, 3, 'omitnan');
    s = std(D{c}, 0, 3, 'omitnan') ./ sqrt(sum(~isnan(D{c}), 3));
    lo = min(lo, min(m - s, [], 'all', 'omitnan')); hi = max(hi, max(m + s, [], 'all', 'omitnan'));
end
pad = 0.05 * max(hi - lo, eps);
yl = [lo - pad, hi + pad];
end

function save_fig(fig, base, p)
if exist('theme', 'file') || exist('theme', 'builtin'), theme(fig, p.theme); end
for i = 1:numel(p.formats)
    switch p.formats{i}
        case 'fig', savefig(fig, [base '.fig']);
        otherwise, exportgraphics(fig, [base '.' p.formats{i}], 'Resolution', p.dpi);
    end
end
end

function L = list_dir(folder, pattern)
% dir() that works the same on Windows, macOS and Linux: drops hidden entries (macOS '._*'
% AppleDouble files and .DS_Store, which match patterns like '*_signals.csv') and sorts by
% name, since dir's order depends on the operating system.
L = dir(fullfile(folder, pattern));
L = L(~startsWith({L.name}, '.'));
[~, order] = sort({L.name});
L = L(order);
end
