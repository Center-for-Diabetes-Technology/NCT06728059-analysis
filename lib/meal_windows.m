function [PP, win] = meal_windows(record, P, starts)
%MEAL_WINDOWS  Post-prandial windows of the supervised admissions.
%
%   [PP, win] = MEAL_WINDOWS(record, P, starts)
%     record  DIAX array, full records aligned with the rows of P
%     P       participants table (LOAD_STUDY)
%     starts  struct, one datetime vector of admission start times per arm,
%             e.g. struct('BPRL', W.hotelBPRL_start, 'BPS', W.hotelBPS_start)
%
%   For each admission, dinner (~18:00 on the first evening) and breakfast
%   (~08:00 the next morning) are located in the meal log (DIAX carbs) within
%   2 h of their nominal time. Each window starts 5 min before the meal and
%   lasts 4 h.
%     PP   table: ID, Treatment, Meal, MealTime, Carbs, TAR10, where TAR10 is
%          the % of the window with CGM >10.0 mmol/L (CGM averaged on a 5-min
%          grid, gaps up to 90 min filled by pchip)
%     win  struct, one DIAX array per arm: the same windows shifted to start
%          at 08:00, so that all meals share one clock in PLOT_COMPARE_CLEAN

meals = {'Dinner',    @(t0) dateshift(t0, 'start', 'day') + hours(18)
         'Breakfast', @(t0) dateshift(t0, 'end', 'day') + hours(8)};
arms = fieldnames(starts)';
for a = arms
    win.(a{1}) = DIAX.empty;
end

rows = cell(0, 6);
for k = 1:numel(record)
    carbs = record(k).carbs;
    if isempty(carbs), continue; end
    for a = arms
        for j = 1:size(meals, 1)
            i = find(abs(carbs.Time - meals{j, 2}(starts.(a{1})(k))) < hours(2), 1);
            if isempty(i), continue; end
            t0 = carbs.Time(i) - minutes(5);
            rows(end + 1, :) = {P.id(k), a{1}, meals{j, 1}, carbs.Time(i), carbs.Value(i), ...
                tar10(record(k).cgm, t0)}; %#ok<AGROW>

            w = record(k).copy();
            w.startDate = t0;
            w.endDate = t0 + hours(4) + minutes(10);
            w.shiftTime(dateshift(w.startDate, 'start', 'day') + hours(8) - w.startDate);
            w.name = sprintf('%d_%s', P.id(k), meals{j, 1});
            win.(a{1})(end + 1) = w;
        end
    end
end
PP = cell2table(rows, 'VariableNames', {'ID', 'Treatment', 'Meal', 'MealTime', 'Carbs', 'TAR10'});
end

function v = tar10(cgm, t0)
% % of the 4-h window starting at t0 with CGM >180 mg/dL (10.0 mmol/L)
n = 48;
x = (0:n - 1)' * 5;                 % minutes from t0
g = nan(n, 1);
if ~isempty(cgm)
    b = discretize(cgm.Time, t0 + minutes([x; n * 5]));
    ok = ~isnan(b);
    if any(ok)
        g = accumarray(b(ok), cgm.Value(ok), [n, 1], @mean, NaN);
    end
end
if sum(~isnan(g)) >= 2
    g = fillmissing(g, 'pchip', 'SamplePoints', x, 'MaxGap', 90, 'EndValues', 'none');
end
v = 100 * mean(g(~isnan(g)) > 180);
end
