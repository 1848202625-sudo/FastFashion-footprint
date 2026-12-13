clc
clear

% Eight-factor comparison with Traditional Apparel for one period.
load('apparel_mrio.mat','X','x3','f3')
load('carbon.mat','carbon')
load('water.mat','water')
load('operations.mat','unitsSold','costOfGoodsSold','averageInventory','releaseFrequency')
load('population.mat','population')

% Select one of the five groups below. Both environmental accounts are used.
groups = ["Other Fast Fashion","H&M Group","Inditex","Gap Inc.","Fast Retailing"];
companyName = "Inditex";
k = find(groups == companyName);
assert(isscalar(k),'Select a company from groups.');
traditional = profile(1,unitsSold,costOfGoodsSold,averageInventory,releaseFrequency);
company = profile(k+1,unitsSold,costOfGoodsSold,averageInventory,releaseFrequency);

n = numel(x3);
A = X ./ x3(:).';
A(:,x3 == 0) = 0;
L = (eye(n) - A) \ eye(n);
accounts = {carbon,water};
labels = ["carbon","blue_water"];
for i = 1:2
    result = decomposeGroup(L,x3,f3,accounts{i},population,traditional,company,28+k);
    file = "sda_" + labels(i) + "_" + replace(companyName," ","_") + ".xlsx";
    writematrix(result.traditional,file,'Sheet','Traditional Apparel','Range','C3');
    writematrix(result.company,file,'Sheet',companyName,'Range','C3');
    for j = 1:8
        writematrix(result.contribution(:,:,j),file,'Sheet',result.factors(j),'Range','C3');
    end
    writematrix(result.residual,file,'Sheet','Residual','Range','C3');
end

function p = profile(col,units,cost,inventory,frequency)
p.unitsSold = units(:,col);
p.costOfGoodsSold = cost(:,col);
p.averageInventory = inventory(:,col);
p.releaseFrequency = frequency(:,col);
end

function result = decomposeGroup(L, x, Y, account, population, traditional, company, sector)
% Eight-factor decomposition of company minus Traditional Apparel.
% L is the Leontief inverse. account holds carbon or blue-water totals.
% Both operating profiles contain regional vectors of units sold, cost of
% goods sold, average inventory and release frequency.
% Sectors 29 to 33 are Other Fast Fashion, H&M Group, Inditex, Gap Inc.
% and Fast Retailing. Contributions are origin by destination by factor.

n = numel(x);
regions = numel(population);
sectors = n / regions;
assert(ismember(sector,29:33));
base = 28:sectors:n;
target = sector:sectors:n;
demand = reshape(sum(reshape(Y,n,[],regions),2),n,regions);
intensity = ratio(account(:),x(:));

% Align the selected group with traditional apparel in each region.
order = 1:n;
order([base target]) = [target base];
a = {intensity, intensity(order)};
b = {L(:,base), L(order,target)};
profiles = {drivers(demand(base,:),traditional,population), ...
            drivers(demand(target,:),company,population)};
result.factors = ["Environmental Intensity","Production Structure", ...
    "Demand-Cost Ratio","Inventory Turnover","Inventory Cost per Garment", ...
    "Consumption per Capita","Consumers per Release","Release Frequency"];

% Aggregate upstream sectors before applying each demand combination.
multiplier = cell(2,2);
for i = 1:2
    for j = 1:2
        impact = a{i} .* b{j};
        multiplier{i,j} = reshape(sum(reshape(impact,sectors,regions,[]),1),regions,regions);
    end
end

% Each bit switches one factor from the reference to the company.
states = dec2bin(0:255,8) - '0';
value = zeros(regions,regions,256);
for t = 1:256
    choice = states(t,:) + 1;
    y = profiles{choice(3)}{1};
    for k = 4:8
        y = y .* profiles{choice(k)}{k-2};
    end
    value(:,:,t) = multiplier{choice(1),choice(2)} * y;
end

% Average marginal changes over all factor orderings (Shapley weights).
result.contribution = zeros(regions,regions,8);
for k = 1:8
    for t = find(states(:,k) == 0).'
        count = sum(states(t,:));
        weight = factorial(count) * factorial(7-count) / factorial(8);
        change = value(:,:,t + 2^(8-k)) - value(:,:,t);
        result.contribution(:,:,k) = result.contribution(:,:,k) + weight * change;
    end
end
result.traditional = multiplier{1,1} * demand(base,:);
result.company = multiplier{2,2} * demand(target,:);
result.residual = result.company - result.traditional - sum(result.contribution,3);
end

function factors = drivers(demand,profile,population)
units = profile.unitsSold(:);
cost = profile.costOfGoodsSold(:);
stock = profile.averageInventory(:);
frequency = profile.releaseFrequency(:);
people = population(:).';
factors = {ratio(demand,cost), ratio(cost,stock), ratio(stock,units), ...
           ratio(units,people), ratio(people,frequency), frequency};
end

function y = ratio(a,b)
y = a ./ b;
y(~isfinite(y)) = 0;
end
