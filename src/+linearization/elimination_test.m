function T = elimination_test(pct, modeIdx, candidates)
%ELIMINATION_TEST Attribute a mode to a state by freezing states, one at a
%   time - the test Ray's thesis used in App. H / section 4.2.1 (freeze a
%   suspect state, re-run QR, see whether the mode disappears).
%
%   T = linearization.elimination_test()            % 100% load, slowest mode
%   T = linearization.elimination_test(50, 1)
%   T = linearization.elimination_test(100, 2, {'hsso','vdrw','c3md'})
%
%   Freezing state i means deleting its row and column from A: the state
%   is held constant, so it no longer carries a mode and no longer feeds
%   the others dynamically. The table reports, for every candidate, how
%   far the target eigenvalue moves and whether it survives at all.
%
%   Candidates default to the states with the highest participation in the
%   target mode, which is the cheap modern shortcut to the same answer -
%   the freeze test is the confirmation, not the search.

arguments
    pct        (1,1) double = 100
    modeIdx    (1,1) double = 1
    candidates cell = {}
end

par = model.Parameters();
lin = linearization.Linearizer(par);
[x0, u0] = linearization.OperatingPoints.load(pct, par);
xeq = lin.trim(x0, u0);
[A, info] = lin.jacobianX(xeq, u0);

free  = info.free;
Af    = A(free, free);
names = model.StateVector.names();
labels= linearization.Linearizer.stateLabels();
M     = linearization.ModalAnalysis.modes(Af, labels(free));
target = M(modeIdx).lambda;

fprintf('\n--- elimination test at %g%% load ---\n', pct);
fprintf('target mode #%d: lambda = %+.6e %+.6ei  (dominant: %s)\n', ...
    modeIdx, real(target), imag(target), strjoin(M(modeIdx).top, ', '));

if isempty(candidates)
    [~, ord] = sort(M(modeIdx).p, 'descend');
    cIdxLocal = ord(1:min(6, numel(ord)));
else
    cIdxLocal = zeros(numel(candidates), 1);
    for i = 1:numel(candidates)
        g = find(strcmpi(names(free), candidates{i}), 1);
        assert(~isempty(g), 'linearization:elimination_test:unknownState', ...
            '"%s" is not a free state at this operating point.', candidates{i});
        cIdxLocal(i) = g;
    end
end

nC = numel(cIdxLocal);
State = strings(nC,1); Part = zeros(nC,1);
NewRe = zeros(nC,1); NewIm = zeros(nC,1); Shift = zeros(nC,1);
Survives = false(nC,1); Stabilizes = false(nC,1);

for i = 1:nC
    j = cIdxLocal(i);
    keep = setdiff(1:size(Af,1), j);
    lam2 = eig(Af(keep, keep));
    [d, m] = min(abs(lam2 - target));
    State(i) = string(names{free(j)});
    Part(i)  = M(modeIdx).p(j);
    NewRe(i) = real(lam2(m));
    NewIm(i) = imag(lam2(m));
    Shift(i) = d;
    % "survives": some eigenvalue of the reduced matrix is still
    % recognizably the target one
    Survives(i)   = d < 0.25*max(abs(target), 1e-6) + 1e-9;
    % "stabilizes": the mode is still there but no longer in the RHP -
    % this is the interesting column, because it names the feedback path
    % that destabilizes the mode rather than the state that carries it
    Stabilizes(i) = Survives(i) && real(target) > 0 && NewRe(i) <= 0;
end

T = table(State, Part, NewRe, NewIm, Shift, Survives, Stabilizes, ...
    'VariableNames', {'frozen_state', 'participation', 'nearest_Re', ...
                      'nearest_Im', 'distance', 'mode_survives', ...
                      'mode_stabilized'});
T = sortrows(T, 'distance', 'descend');
disp(T);
gone = T.frozen_state(~T.mode_survives);
if isempty(gone)
    fprintf(['No single freeze removes the mode: it is genuinely ' ...
             'distributed over several states.\n']);
else
    fprintf('Freezing %s removes the mode -> the mode LIVES there.\n', ...
        strjoin(cellstr(gone).', ', '));
end
fix = T.frozen_state(T.mode_stabilized);
if ~isempty(fix)
    fprintf(['Freezing %s leaves the mode in place but moves it into the ' ...
             'LHP\n  -> that is the feedback path DRIVING the ' ...
             'instability.\n'], strjoin(cellstr(fix).', ', '));
end
end
