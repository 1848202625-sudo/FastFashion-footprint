clc
clear

% Joint mitigation. Use the MRIO for the period under study.
load('apparel_mrio.mat','X','x3','f3')
load('carbon.mat','carbon')
load('water.mat','water')
load('operations.mat','unitsSold')
load('operations.mat','releaseFrequency')
load('releases.mat','futureFrequency')
load('technology.mat','carbonRatio','waterRatio')

% Operating data contain Traditional Apparel followed by these five groups.
groups = ["Other Fast Fashion","H&M Group","Inditex","Gap Inc.","Fast Retailing"];
nSec = 70;
n = numel(x3);
nReg = n / nSec;
sales = unitsSold(:,2:6);
assert(isequal(size(sales),[nReg 5]));
x = x3(:);
A = X ./ x.';
A(:,x == 0) = 0;
system = decomposition(eye(n) - A);
intensity = [carbon(:),water(:)] ./ x;
intensity(x == 0,:) = 0;
F = reshape(sum(reshape(f3,n,[],nReg),2),n,nReg);

% Remaining fractions of direct intensity by producing region.
ratios = [carbonRatio(:),waterRatio(:)];
assert(isequal(size(ratios),[nReg 2]));
intensity = intensity .* repelem(ratios,nSec,1);

% Future frequency covers the five fast-fashion groups only.
assert(isequal(size(futureFrequency),[nReg 5]));
releaseRatio = futureFrequency ./ releaseFrequency(:,2:6);
releaseRatio(~isfinite(releaseRatio)) = 0;

for k = 1:5
    rows = (28+k):nSec:n;
    perUnit = F(rows,:) ./ sales(:,k);
    perUnit(~isfinite(perUnit)) = 0;
    demand = zeros(n,nReg);
    demand(rows,:) = perUnit .* sales(:,k) .* releaseRatio(:,k);
    output = system \ demand;

    % Aggregate upstream sectors to origin by destination.
    C = reshape(sum(reshape(intensity(:,1).*output,nSec,nReg,nReg),1),nReg,nReg);
    W = reshape(sum(reshape(intensity(:,2).*output,nSec,nReg,nReg),1),nReg,nReg);
    writematrix(C,'carbon_footprint_S3.xlsx','Sheet',groups(k),'Range','C3');
    writematrix(W,'blue_water_footprint_S3.xlsx','Sheet',groups(k),'Range','C3');
end
