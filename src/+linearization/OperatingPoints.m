classdef OperatingPoints
%OPERATINGPOINTS Load levels analysed by the linearization package.
%   The counterpart of model.SteadyState in the Ray replication: it pairs
%   each published/trimmed operating state with the exogenous input vector
%   that holds the plant there.
%
%   Usoro's plant runs boiler-following against an infinite bus, so the
%   inputs are  u = [ldc; nelec; velec]  with the grid at its nominal
%   values; only the LDC demand changes with load. The LDC scale is
%   1-5 V with 5 V = 100% = 600 MW, so ldc = 5*(load fraction).
%
%   The 77.5% and 50% states come from src/tools/trim_operating_points.m
%   (+model/ic775.mat, +model/ic50.mat); run it once before analysing
%   those levels.

    methods (Static)
        function [x0, u0] = load(pct, par)
            %LOAD Operating state and input vector for a load level.
            %   pct in {100, 77.5, 50}.
            arguments
                pct (1,1) double
                par (1,1) model.Parameters = model.Parameters()
            end
            switch pct
                case 100
                    x0 = model.InitialConditions.at100();
                case 77.5
                    x0 = model.InitialConditions.at775();
                case 50
                    x0 = model.InitialConditions.at50();
                otherwise
                    error('linearization:OperatingPoints:load', ...
                        ['Unknown load level %g. The model ships states ' ...
                         'for 100, 77.5 and 50%% only; add one by ' ...
                         'trimming (see src/tools/trim_operating_points.m).'], pct);
            end
            u0 = [linearization.OperatingPoints.ldcOf(pct); ...
                  par.nelec; par.velec];
        end

        function ldc = ldcOf(pct)
            %LDCOF LDC demand signal for a load percentage (5 V = 100%).
            ldc = 5*pct/100;
        end

        function pcts = levels()
            %LEVELS Load levels with a shipped operating state.
            pcts = [100, 77.5, 50];
        end

        function mw = ratedMW()
            %RATEDMW Unit rating: 600 MW (thesis Ch. II).
            mw = 600;
        end

        function tf = available(pct)
            %AVAILABLE True if the operating state for pct can be loaded.
            %   The trimmed points need src/tools/trim_operating_points.m
            %   to have been run once.
            switch pct
                case 100,  tf = true;
                case 77.5, tf = linearization.OperatingPoints.hasFile('ic775.mat');
                case 50,   tf = linearization.OperatingPoints.hasFile('ic50.mat');
                otherwise, tf = false;
            end
        end
    end

    methods (Static, Access = private)
        function tf = hasFile(name)
            here   = fileparts(mfilename('fullpath'));   % src/+linearization
            srcdir = fileparts(here);                    % src
            tf = isfile(fullfile(srcdir, '+model', name));
        end
    end
end
