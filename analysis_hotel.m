%% NCT06728059 - supervised (hotel) phase, randomized crossover
% AIDANET + BPRL versus AIDANET + BPS on two consecutive 18-h admissions
% (18:00 to 12:00, one dinner and one breakfast each). Outcomes cover the
% whole admission (see PERIOD_METRICS); the treatment effect is estimated with
%   outcome ~ Sequence + Treatment + Admission + Age + HbA1c + (1|ID)
% and time in range is also tested for non-inferiority (margin -5%).
% Analysis population: HOTEL_ANALYSIS_POPULATION (BPRL active).
%
% Writes to results/<dataset>/hotel/:
%   table_outcomes_{overall,day,night}.csv      outcome tables
%   table_outcomes_overall_all_randomized.csv   sensitivity, no exclusion
%   outcomes_*.csv                              participant-level outcomes
%   postprandial.csv, postprandial_test.csv     4-h post-meal time >10 mmol/L
%   figure_admission.png, figure_postprandial.png

clear; close all;
cfg = study_config();
outDir = fullfile(cfg.resultsDir, 'hotel');
if ~isfolder(outDir), mkdir(outDir); end

S = load_study(cfg.dataDir);
P = S.participants;
keep = hotel_analysis_population(P);
fprintf('Supervised phase: %d of %d participants in the analysis population.\n', sum(keep), numel(keep));

rhs = 'Sequence + Treatment + Admission + Age + HbA1c + (1|ID)';
nonInf = struct('metric', 'TIR', 'margin', -5);

%% Outcome tables
populations = {'', keep; '_all_randomized', true(size(keep))};
for pop = 1:size(populations, 1)
    sel = populations{pop, 2};
    windowNames = {'overall', 'day', 'night'};
    if pop > 1, windowNames = {'overall'}; end
    for window = windowNames
        T = period_table(P(sel, :), {'BPS', S.hotelBPS(sel); 'BPRL', S.hotelBPRL(sel)}, 'admission', window{1});
        tag = [window{1}, populations{pop, 1}];
        writetable(T, fullfile(outDir, sprintf('outcomes_%s.csv', tag)));
        ni = [];
        if strcmp(window{1}, 'overall'), ni = nonInf; end
        tab = outcome_table(T, rhs, {'BPRL', 'BPS'}, ni);
        writetable(tab, fullfile(outDir, sprintf('table_outcomes_%s.csv', tag)));
        fprintf('\nSupervised, %s (hours of CGM: %s)\n', tag, mat2str(round(T.evaluable_n', 1)));
        disp(tab);
        if pop == 1 && strcmp(window{1}, 'overall')
            Toverall = T;
        end
    end
end

%% Figure: admission profile (18:00 to 12:00)
% Thermometer and insulin bars show the participant means of the overall table.
[thermo, insulin] = figure_summary(Toverall, {'BPRL', 'BPS'});
fig = plot_compare_clean({S.hotelBPRL(keep), S.hotelBPS(keep)}, ...
    'name', {'AIDANET+BPRL', 'AIDANET'}, ...
    'thermo', true, ...
    'graphpercent', 0.645, ...
    'bolus_type', 'carb', ...
    'insulin', true, ...
    'units', 'mmol', ...
    'thermo_outcomes', thermo, ...
    'insulin_override', insulin, ...
    'title', '');
fig.Position = [0.01, 0.26, 0.95, 0.5];
print(fig, fullfile(outDir, 'figure_admission.png'), '-dpng', '-r300');

%% Post-prandial: 4-h windows after dinner and breakfast (see MEAL_WINDOWS)
W = S.window(keep, :);
[PP, win] = meal_windows(S.record(keep), P(keep, :), ...
    struct('BPRL', W.hotelBPRL_start, 'BPS', W.hotelBPS_start));
if isempty(PP)
    warning('No supervised-admission meals in the records; post-prandial analysis skipped.');
    return;
end
writetable(PP, fullfile(outDir, 'postprandial.csv'));

% paired t-test, BPRL - BPS, matched by participant and meal
pairs = innerjoin( ...
    renamevars(PP(PP.Treatment == "BPRL", {'ID', 'Meal', 'TAR10'}), 'TAR10', 'BPRL'), ...
    renamevars(PP(PP.Treatment == "BPS", {'ID', 'Meal', 'TAR10'}), 'TAR10', 'BPS'), ...
    'Keys', {'ID', 'Meal'});
d = pairs.BPRL - pairs.BPS;
[~, p, ci] = ttest(d);
test = table(height(pairs), mean(d), ci(1), ci(2), p, ...
    'VariableNames', {'N_pairs', 'MeanDiff_BPRL_minus_BPS', 'CI95_low', 'CI95_high', 'p'});
writetable(test, fullfile(outDir, 'postprandial_test.csv'));
fprintf('\nPost-prandial %% time >10.0 mmol/L, BPRL - BPS (paired by meal):\n');
disp(test);

fig = plot_compare_clean({win.BPRL, win.BPS}, ...
    'name', {'AIDANET+BPRL', 'AIDANET'}, ...
    'thermo', true, ...
    'graphpercent', 0.57, ...
    'insulin_dt', 30, ...
    'bolus_type', 'carb', ...
    'insulin', true, ...
    'units', 'mmol', ...
    'title', '');
fig.Position = [0.01, 0.26, 0.97, 0.65];
print(fig, fullfile(outDir, 'figure_postprandial.png'), '-dpng', '-r300');
