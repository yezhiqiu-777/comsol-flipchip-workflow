function [model, metaBuild] = build_model(cfg)
%BUILD_MODEL Construct 2D plane-stress flip-chip assembly (Form Union, 4 named material selections).

import com.comsol.model.*
import com.comsol.model.util.*

model = ModelUtil.create(cfg.model_tag);
model.label('flipchip_native pack01: 2D synthetic flip-chip cooling warpage (ref #131051)');

pdefs = params_define(model,cfg.d);

c = model.component.create('comp1', true);
g = c.geom.create('geom1', 2);
g.lengthUnit('mm');

% 1. Substrate: x in [0, 10] mm, y in [0, H_sub] mm
r_sub = g.feature.create('sub', 'Rectangle');
r_sub.label('Substrate (0..10 x 0..H_sub)');
r_sub.set('pos', {'0[mm]', '0[mm]'});
r_sub.set('size', {'L_sub', 'H_sub'});
r_sub.set('selresult', 'on');

% 2. Silicon die: x in [1, 9] mm, y in [y_die_min, y_die_max] mm
r_die = g.feature.create('die', 'Rectangle');
r_die.label('Silicon Die (1..9 x y_die_min..y_die_max)');
r_die.set('pos', {'x_die_min', 'y_die_min'});
r_die.set('size', {'L_die', 'H_die'});
r_die.set('selresult', 'on');

% 3. Five discrete solder bumps: centers x = 2, 3.5, 5, 6.5, 8 mm, width 0.24 mm, height 0.12 mm
bumpSelTags = cell(1, 5);
for k = 1:5
    btag = sprintf('bump%d', k);
    rb = g.feature.create(btag, 'Rectangle');
    rb.label(sprintf('Solder Joint %d', k));
    rb.set('pos', {sprintf('xc_b%d - w_bump/2', k), 'y_inter_min'});
    rb.set('size', {'w_bump', 'h_bump'});
    rb.set('selresult', 'on');
    bumpSelTags{k} = sprintf('geom1_%s_dom', btag);
end

% 4. Six non-overlapping underfill segments filling remaining x in [1, 9] mm, y in [H_sub, y_die_min] mm
ufPosExpr = {
    'x_die_min';
    'xc_b1 + w_bump/2';
    'xc_b2 + w_bump/2';
    'xc_b3 + w_bump/2';
    'xc_b4 + w_bump/2';
    'xc_b5 + w_bump/2'
};
ufWidthExpr = {
    '(xc_b1 - w_bump/2) - x_die_min';
    '(xc_b2 - w_bump/2) - (xc_b1 + w_bump/2)';
    '(xc_b3 - w_bump/2) - (xc_b2 + w_bump/2)';
    '(xc_b4 - w_bump/2) - (xc_b3 + w_bump/2)';
    '(xc_b5 - w_bump/2) - (xc_b4 + w_bump/2)';
    'x_die_max - (xc_b5 + w_bump/2)'
};
ufSelTags = cell(1, 6);
for k = 1:6
    utag = sprintf('uf%d', k);
    ru = g.feature.create(utag, 'Rectangle');
    ru.label(sprintf('Underfill Segment %d', k));
    ru.set('pos', {ufPosExpr{k}, 'y_inter_min'});
    ru.set('size', {ufWidthExpr{k}, 'H_inter'});
    ru.set('selresult', 'on');
    ufSelTags{k} = sprintf('geom1_%s_dom', utag);
end

% Form Union ensuring perfectly bonded conformal interfaces
g.feature('fin').set('action', 'union');
assert(strcmp(char(g.feature('fin').getString('action')), 'union'), 'Geometry finalize must be Form Union.');
g.run;

nDomTotal = double(g.getNDomains());
assert(nDomTotal == 13, 'Expected 13 non-overlapping 2D domains after Form Union, got %d.', nDomTotal);

% 5. Component-level named selections (zero bare entity IDs)
u_sub = c.selection.create('sel_substrate', 'Union');
u_sub.geom('geom1', 2);
u_sub.label('Substrate Material Domains');
u_sub.set('input', {'geom1_sub_dom'});

u_die = c.selection.create('sel_die', 'Union');
u_die.geom('geom1', 2);
u_die.label('Silicon Die Material Domains');
u_die.set('input', {'geom1_die_dom'});

u_sol = c.selection.create('sel_solder', 'Union');
u_sol.geom('geom1', 2);
u_sol.label('Solder Joint Material Domains');
u_sol.set('input', bumpSelTags);

u_uf = c.selection.create('sel_underfill', 'Union');
u_uf.geom('geom1', 2);
u_uf.label('Underfill Material Domains');
u_uf.set('input', ufSelTags);

u_thin = c.selection.create('sel_thin_layers', 'Union');
u_thin.geom('geom1', 2);
u_thin.label('Thin Layers (Silicon Die + Solder + Underfill)');
u_thin.set('input', {'sel_die', 'sel_solder', 'sel_underfill'});

left = c.selection.create('sel_left_clamp', 'Box');
left.geom('geom1', 1);
left.label('Substrate Left Edge x=0 (y: 0..H_sub)');
left.set('condition', 'inside');
left.set('xmin', '-0.001[mm]');
left.set('xmax', '0.001[mm]');
left.set('ymin', '-0.001[mm]');
left.set('ymax', 'H_sub+0.001[mm]');

% 6. Four synthetic materials bound to the four material named selections
add_iso_material(c, 'mat_substrate', 'Substrate (Synthetic)',   'sel_substrate', 'E_sub',    'nu_sub',    'alpha_sub');
add_iso_material(c, 'mat_die',       'Silicon Die (Synthetic)', 'sel_die',       'E_die',    'nu_die',    'alpha_die');
add_iso_material(c, 'mat_solder',    'Solder (Synthetic)',      'sel_solder',    'E_solder', 'nu_solder', 'alpha_solder');
add_iso_material(c, 'mat_underfill', 'Underfill (Synthetic)',   'sel_underfill', 'E_uf',     'nu_uf',     'alpha_uf');

% 7. Solid Mechanics: 2D Plane Stress, small strain, prescribed uniform thermal strain
f = c.physics.create('solid', 'SolidMechanics', 'geom1');
f.prop('Type2D').set('Type2D', 'PlaneStress');
assert(strcmp(char(f.prop('Type2D').getString('Type2D')), 'PlaneStress'), 'SolidMechanics 2D approximation must be PlaneStress.');
try
    f.prop('d').set('d', 'd_plane');
catch
end

fix = f.feature.create('left_clamp', 'Fixed', 1);
fix.label('Fixed Substrate Left Edge x=0');
fix.selection.named('sel_left_clamp');

add_thermal_expansion(f, 'te_substrate', 'Thermal Expansion - Substrate', 'sel_substrate', 'alpha_sub');
add_thermal_expansion(f, 'te_die',       'Thermal Expansion - Silicon',   'sel_die',       'alpha_die');
add_thermal_expansion(f, 'te_solder',    'Thermal Expansion - Solder',    'sel_solder',    'alpha_solder');
add_thermal_expansion(f, 'te_underfill', 'Thermal Expansion - Underfill', 'sel_underfill', 'alpha_uf');

% 8. Mesh sequence: root global Size (outer/substrate) + local thin-layer Size + FreeTri
msh = c.mesh.create('mesh1');
sz_outer = msh.feature('size');
sz_outer.label('Outer / Global Mesh Size');
sz_outer.set('custom', 'on');
sz_outer.set('hmax', 'h_outer_active');
sz_outer.set('hmin', '0.002[mm]');
sz_outer.set('hgrad', '1.3');

sz_thin = msh.feature.create('size_thin', 'Size');
sz_thin.label('Thin Layers Local Mesh Size');
sz_thin.selection.geom('geom1', 2);
sz_thin.selection.named('sel_thin_layers');
sz_thin.set('custom', 'on');
sz_thin.set('hmaxactive', 'on');
sz_thin.set('hmax', 'h_thin_active');
sz_thin.set('hminactive', 'on');
sz_thin.set('hmin', '0.002[mm]');
sz_thin.set('hgradactive', 'on');
sz_thin.set('hgrad', '1.25');

ftri = msh.feature.create('ftri1', 'FreeTri');
ftri.label('Unstructured Triangular Mesh');

% 9. Linear Stationary study (small deformation: geometricNonlinearity = off, default tolerances)
std = model.study.create('std1');
stat = std.feature.create('stat', 'Stationary');
stat.set('geometricNonlinearity', false);
gnlStr = lower(char(stat.getString('geometricNonlinearity')));
assert(ismember(gnlStr, {'off', 'false'}), 'Small-strain required: geometricNonlinearity must be off, got %s.', gnlStr);

metaBuild = struct();
metaBuild.param_defs = pdefs;
metaBuild.n_domains_total = nDomTotal;
metaBuild.form_union_action = char(g.feature('fin').getString('action'));
metaBuild.type_2d = char(f.prop('Type2D').getString('Type2D'));
metaBuild.geometric_nonlinearity = gnlStr;
end

function add_iso_material(c, mtag, mlabel, selTag, eParam, nuParam, alphaParam)
m = c.material.create(mtag, 'Common');
m.label(mlabel);
m.selection.named(selTag);
p = m.propertyGroup('def');
p.set('youngsmodulus', eParam);
p.set('poissonsratio', nuParam);
p.set('thermalexpansioncoefficient', {alphaParam,'0','0','0',alphaParam,'0','0','0',alphaParam});
end

function add_thermal_expansion(f, tetag, telabel, selTag, alphaParam)
te = f.feature('lemm1').feature.create(tetag, 'ThermalExpansion', 2);
te.label(telabel);
te.selection.named(selTag);
te.set('minput_temperature_src', 'userdef');
te.set('minput_temperature', 'T_load');
te.set('minput_strainreferencetemperature_src', 'userdef');
te.set('minput_strainreferencetemperature', 'T_ref');
te.set('alpha_mat', 'userdef');
te.set('alpha', {alphaParam,'0','0','0',alphaParam,'0','0','0',alphaParam});
end
