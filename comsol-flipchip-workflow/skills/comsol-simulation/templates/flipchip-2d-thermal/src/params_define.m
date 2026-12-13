function pdefs = params_define(model,d)
%PARAMS_DEFINE Define all explicit-unit parameters on COMSOL model matching specs/case.md.

% Columns: {name, expression, description}
rows = {
    % Geometry parameters (mm)
    'L_sub',          '10[mm]',       'Substrate total length (x: 0..10 mm)';
    'H_sub',          sprintf('%.12g[mm]', d.H),      'Substrate thickness';
    'x_die_min',      '1[mm]',        'Silicon die and interconnect left x coordinate';
    'x_die_max',      '9[mm]',        'Silicon die and interconnect right x coordinate';
    'L_die',          '8[mm]',        'Silicon die and interconnect span (x: 1..9 mm)';
    'y_inter_min',    sprintf('%.12g[mm]', d.H),      'Interconnect layer bottom y coordinate';
    'H_inter',        '0.12[mm]',     sprintf('Interconnect layer height (y: %.9g..%.9g mm)', d.H, d.bottom);
    'y_die_min',      sprintf('%.12g[mm]', d.bottom),     'Silicon die bottom y coordinate';
    'H_die',          '0.2[mm]',      sprintf('Silicon die thickness (y: %.9g..%.9g mm)', d.bottom, d.top);
    'y_die_max',      sprintf('%.12g[mm]', d.top),     'Silicon die top y coordinate';
    'w_bump',         '0.24[mm]',     'Solder joint width';
    'h_bump',         '0.12[mm]',     'Solder joint height';
    'xc_b1',          '2[mm]',        'Solder joint 1 center x coordinate';
    'xc_b2',          '3.5[mm]',      'Solder joint 2 center x coordinate';
    'xc_b3',          '5[mm]',        'Solder joint 3 center x coordinate';
    'xc_b4',          '6.5[mm]',      'Solder joint 4 center x coordinate';
    'xc_b5',          '8[mm]',        'Solder joint 5 center x coordinate';
    'd_plane',        '1[m]',         'Out-of-plane unit thickness for 2D plane stress';

    % Synthetic material properties: Substrate (25 GPa, 0.28, 14 ppm/K)
    'E_sub',          '25[GPa]',      'Substrate Youngs modulus (synthetic)';
    'nu_sub',         '0.28[1]',      'Substrate Poissons ratio (synthetic)';
    'alpha_sub',      '14e-6[1/K]',   'Substrate secant CTE (synthetic, 14 ppm/K)';

    % Synthetic material properties: Silicon die (130 GPa, 0.28, 2.6 ppm/K)
    'E_die',          '130[GPa]',     'Silicon die Youngs modulus (synthetic)';
    'nu_die',         '0.28[1]',      'Silicon die Poissons ratio (synthetic)';
    'alpha_die',      '2.6e-6[1/K]',  'Silicon die secant CTE (synthetic, 2.6 ppm/K)';

    % Synthetic material properties: Solder joints (35 GPa, 0.34, 22 ppm/K)
    'E_solder',       '35[GPa]',      'Solder joint Youngs modulus (synthetic)';
    'nu_solder',      '0.34[1]',      'Solder joint Poissons ratio (synthetic)';
    'alpha_solder',   '22e-6[1/K]',   'Solder joint secant CTE (synthetic, 22 ppm/K)';

    % Synthetic material properties: Underfill (8 GPa, 0.32, 32 ppm/K)
    'E_uf',           '8[GPa]',       'Underfill Youngs modulus (synthetic)';
    'nu_uf',          '0.32[1]',      'Underfill Poissons ratio (synthetic)';
    'alpha_uf',       '32e-6[1/K]',   'Underfill secant CTE (synthetic, 32 ppm/K)';

    % Thermal load parameters (stress-free 125 degC -> uniform 25 degC)
    'T_ref',          '125[degC]',    'Stress-free reference temperature';
    'T_cool',         '25[degC]',     'Target uniform cooled temperature';
    'T_load',         '25[degC]',     'Active prescribed uniform temperature load';

    % Mesh control parameters (two-level local thin-layer hmax + coarser outer hmax)
    'h_thin_coarse',  '0.045[mm]',    'Coarse level local hmax in thin layers (die + solder + underfill)';
    'h_thin_fine',    '0.025[mm]',    'Fine level local hmax in thin layers (die + solder + underfill)';
    'h_outer_coarse', '0.12[mm]',     'Coarse level outer/global hmax in substrate';
    'h_outer_fine',   '0.07[mm]',     'Fine level outer/global hmax in substrate';
    'h_thin_active',  '0.045[mm]',    'Active local hmax in thin layers';
    'h_outer_active', '0.12[mm]',     'Active outer/global hmax in substrate';

    % Sampling coordinates inside silicon die
    'y_sample',       sprintf('%.12g[mm]', d.sample),     'Sampling y coordinate inside silicon die mid-plane';
    'x_s1',           '2[mm]',        'Sampling x1 coordinate for chord height';
    'x_s2',           '5[mm]',        'Sampling x2 coordinate for chord height';
    'x_s3',           '8[mm]',        'Sampling x3 coordinate for chord height'
};

for i = 1:size(rows, 1)
    model.param.set(rows{i, 1}, rows{i, 2}, rows{i, 3});
end

pdefs = rows;
end
