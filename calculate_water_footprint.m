clc
clear

% Blue water footprint for one period. Direct totals follow the MRIO account order.
load('apparel_mrio.mat','X','x3','f3')
load('water.mat','water')

Z = X;
x = x3(:);
Y = f3;
nRegions = numel(x) / 70;
assert(numel(water) == numel(x));

n = numel(x);
sectors = n / nRegions;
categories = size(Y,2) / nRegions;
A = Z ./ x.';
A(:,x == 0) = 0;
intensity = water(:) ./ x;
intensity(x == 0) = 0;
system = decomposition(eye(n) - A);

result.groups = ["All Apparel","Traditional Apparel","Other Fast Fashion", ...
                 "H&M Group","Inditex","Gap Inc.","Fast Retailing"];
for k = 1:6
    rows = (27+k):sectors:n;
    demand = zeros(size(Y));
    demand(rows,:) = Y(rows,:);
    footprint = intensity .* (system \ demand);
    result.production(:,:,k+1) = reshape(sum(footprint,2),sectors,nRegions);
    byOrigin = sum(reshape(footprint,sectors,nRegions,[]),1);
    result.detail(:,:,k+1) = reshape(byOrigin,nRegions,[]);
end

% Sum the six disjoint sectors, then merge demand categories by destination.
result.production(:,:,1) = sum(result.production(:,:,2:7),3);
result.detail(:,:,1) = sum(result.detail(:,:,2:7),3);
detail = reshape(result.detail,nRegions,categories,nRegions,7);
result.consumption = reshape(sum(detail,2),nRegions,nRegions,7);

% Production by sector and origin, consumption by origin and destination.
for k = 1:numel(result.groups)
    group = result.groups(k);
    writematrix(result.production(:,:,k),'blue_water_footprint.xlsx', ...
        'Sheet',"Prod - " + group,'Range','C3');
    writematrix(result.consumption(:,:,k),'blue_water_footprint.xlsx', ...
        'Sheet',"Cons - " + group,'Range','C3');
    writematrix(result.detail(:,:,k),'blue_water_footprint_detail.xlsx', ...
        'Sheet',group,'Range','C3');
end
