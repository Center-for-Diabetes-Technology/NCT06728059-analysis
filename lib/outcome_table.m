function T = outcome_table(data, rhs, armNames, nonInferiority)
%OUTCOME_TABLE  Outcome table: per-arm summary and treatment effect per outcome.
%
%   T = OUTCOME_TABLE(data, rhs, armNames, nonInferiority)
%     data            long table, one row per participant-period, with columns
%                     ID, Treatment (categorical, reference 'BPS', other
%                     'BPRL'), the covariates named in rhs, and one column per
%                     outcome of OUTCOME_METRICS.
%     rhs             right-hand side of the mixed model, e.g.
%                     'Treatment + Admission + Age + HbA1c + (1|ID)'
%     armNames        column headers for the BPRL and BPS summaries
%     nonInferiority  [] or struct('metric', 'TIR', 'margin', -5)
%
%   Each arm is summarized as mean (SD) when a Lilliefors test does not reject
%   normality in at least one arm, otherwise as median [IQR]. The estimated
%   treatment difference (ETD, BPRL - BPS) is the Treatment coefficient of a
%   linear mixed model with a random intercept per participant; its p-value
%   uses Satterthwaite degrees of freedom and its 95% CI the residual degrees
%   of freedom. The optional non-inferiority
%   test is one-sided (z test), with a 90% CI.

M = outcome_metrics();
vars = unique([{'ID', 'Treatment'}, regexp(rhs, '[A-Za-z_]\w*', 'match')], 'stable');
isBPRL = data.Treatment == 'BPRL';
isBPS = data.Treatment == 'BPS';

rows = cell(size(M, 1), 7);
for k = 1:size(M, 1)
    y = data.(M{k, 1});
    a = y(isBPRL & ~isnan(y));
    b = y(isBPS & ~isnan(y));

    useMean = numel(a) > 2 && numel(b) > 2 && (is_normal(a) || is_normal(b));
    rows(k, 1:3) = {M{k, 2}, describe(a, useMean), describe(b, useMean)};
    rows(k, 6:7) = {numel(a), numel(b)};
    rows{k, 5} = '';

    if all([a; b] == 0)
        rows{k, 4} = 'N/A';
        continue;
    end

    tbl = rmmissing(data(:, [vars, M(k, 1)]));
    lme = fitlme(tbl, sprintf('%s ~ %s', M{k, 1}, rhs));
    av = anova(lme, 'DFMethod', 'satterthwaite');
    p = av.pValue(strcmp(av.Term, 'Treatment'));
    i = strcmp(lme.CoefficientNames, 'Treatment_BPRL');
    if ~any(i)  % only one arm left after removing missing values
        rows{k, 4} = 'N/A';
        continue;
    end
    est = lme.Coefficients.Estimate(i);
    ci = coefCI(lme, 'Alpha', 0.05);
    rows{k, 4} = sprintf('%.2f (%.2f to %.2f) %s', est, ci(i, 1), ci(i, 2), format_p(p, 2));

    if ~isempty(nonInferiority) && strcmp(M{k, 1}, nonInferiority.metric)
        se = lme.Coefficients.SE(i);
        pNI = 1 - normcdf((est - nonInferiority.margin) / se);
        ci90 = est + se * norminv([0.05, 0.95]);
        rows{k, 5} = sprintf('margin %g: %.2f (%.2f to %.2f) %s', ...
            nonInferiority.margin, est, ci90(1), ci90(2), format_p(pNI, 3));
    end
end

T = cell2table(rows, 'VariableNames', [{'Metric'}, armNames, ...
    {'ETD_95CI_p', 'NonInferiority_90CI_p'}, strcat('N_', armNames)]);
end

function tf = is_normal(x)
try
    tf = lillietest(x) == 0;
catch
    tf = false;  % e.g. constant vector
end
end

function s = describe(x, useMean)
if isempty(x)
    s = 'N/A';
elseif useMean
    s = sprintf('%.1f (%.1f)', mean(x), std(x));
else
    s = sprintf('%.1f [%.1f, %.1f]', median(x), prctile(x, 25), prctile(x, 75));
end
end

function s = format_p(p, digits)
if isempty(p) || isnan(p)
    s = 'N/A';
elseif p < 0.001
    s = 'p<0.001';
else
    s = sprintf(['p=%.', num2str(digits), 'f'], p);
end
end
