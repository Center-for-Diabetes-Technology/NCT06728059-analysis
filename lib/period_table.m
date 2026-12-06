function T = period_table(P, groups, kind, window)
%PERIOD_TABLE  Long table of outcomes, one row per participant-period.
%
%   T = PERIOD_TABLE(P, groups, kind, window)
%     P       participants table (LOAD_STUDY)
%     groups  n x 2 cell {treatment, DIAX array aligned with P}, e.g.
%             {'BPS', S.week1; 'BPRL', S.week2}
%     kind, window   passed to PERIOD_METRICS
%   Columns: ID, Treatment (categorical, reference BPS), Sequence, Admission,
%   Age, HbA1c (mmol/mol), evaluable_n and the outcomes of OUTCOME_METRICS.

rows = {};
for g = 1:size(groups, 1)
    for k = 1:height(P)
        m = period_metrics(groups{g, 2}(k), kind, window);
        r = struct('ID', P.id(k), 'Treatment', groups{g, 1}, 'Sequence', P.sequence(k), ...
            'Admission', P.admission(k), 'Age', P.age(k), 'HbA1c', P.hba1c_mmol(k));
        for f = fieldnames(m)'
            r.(f{1}) = m.(f{1});
        end
        rows{end + 1, 1} = r; %#ok<AGROW>
    end
end
T = struct2table([rows{:}]');
T.ID = categorical(T.ID);
T.Treatment = categorical(T.Treatment, {'BPS', 'BPRL'});
T.Sequence = categorical(T.Sequence);
T.Admission = categorical(T.Admission);
end
