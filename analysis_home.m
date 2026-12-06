%% NCT06728059 - at-home phase
% Week 1 (AIDANET + BPS) versus week 2 (AIDANET + BPRL), 6 noon-to-noon days
% each. Outcomes are daily averages over evaluable days (see PERIOD_METRICS);
% the treatment effect is estimated with
%   outcome ~ Treatment + Admission + Age + HbA1c + (1|ID).
%
% Writes to results/<dataset>/home/:
%   table_outcomes_{overall,day,night}.csv   outcome tables
%   outcomes_{overall,day,night}.csv         participant-level outcomes
%   figure_week1_vs_week2.png                24-h glucose/insulin profile and outcomes

clear; close all;
cfg = study_config();
outDir = fullfile(cfg.resultsDir, 'home');
if ~isfolder(outDir), mkdir(outDir); end

S = load_study(cfg.dataDir);
P = S.participants;
groups = {'BPS', S.week1; 'BPRL', S.week2};
rhs = 'Treatment + Admission + Age + HbA1c + (1|ID)';

for window = {'overall', 'day', 'night'}
    T = period_table(P, groups, 'daily', window{1});
    writetable(T, fullfile(outDir, sprintf('outcomes_%s.csv', window{1})));
    tab = outcome_table(T, rhs, {'Week2_BPRL', 'Week1_BPS'}, []);
    writetable(tab, fullfile(outDir, sprintf('table_outcomes_%s.csv', window{1})));
    fprintf('\nAt home, %s (evaluable days per week: %s)\n', window{1}, ...
        mat2str(T.evaluable_n'));
    disp(tab);
    if strcmp(window{1}, 'overall')
        Toverall = T;
    end
end

%% Figure: 24-h profile, week 2 vs week 1
% Thermometer and insulin bars show the participant means of the overall table.
[thermo, insulin] = figure_summary(Toverall, {'BPRL', 'BPS'});
fig = plot_compare_clean({S.week2, S.week1}, ...
    'name', {'Week-2', 'Week-1'}, ...
    'thermo', true, ...
    'graphpercent', 0.645, ...
    'bolus_type', 'carb', ...
    'insulin', true, ...
    'units', 'mmol', ...
    'thermo_outcomes', thermo, ...
    'insulin_override', insulin, ...
    'title', '');
fig.Position = [0.01, 0.26, 0.99, 0.5];
print(fig, fullfile(outDir, 'figure_week1_vs_week2.png'), '-dpng', '-r300');
