package com.rsos.phonebridge;

import android.content.pm.PackageManager;
import android.os.Bundle;
import android.view.Menu;
import android.view.MenuItem;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.TextView;
import android.widget.Toast;

import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.annotation.NonNull;
import androidx.appcompat.app.AppCompatActivity;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;

import com.google.android.material.appbar.MaterialToolbar;
import com.google.android.material.button.MaterialButton;
import com.google.android.material.materialswitch.MaterialSwitch;

import java.util.List;
import java.util.UUID;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public class MainActivity extends AppCompatActivity {

    private final ExecutorService executor = Executors.newSingleThreadExecutor();

    private BridgeConfig config;
    private boolean rootVerified = false;
    private TermuxManager.TermuxInfo currentTermuxInfo;

    private View cardRootWarning;
    private View cardTermuxWarning;
    private TextView tvTermuxWarningTitle;
    private TextView tvTermuxWarningText;
    private MaterialButton btnLaunchTermux;
    private View layoutMainContent;
    private FrameLayout layoutLoadingOverlay;
    private TextView tvLoadingStatus;

    private MaterialSwitch switchEnabled;
    private MaterialSwitch switchBoot;
    private MaterialSwitch switchInteractive;
    private TextView tvAuthToken;
    private TextView tvPermissionsStatus;
    private Button btnRequestPermissions;

    private final ActivityResultLauncher<String[]> permissionLauncher =
            registerForActivityResult(new ActivityResultContracts.RequestMultiplePermissions(), result -> updatePermissionStatus());

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        WindowCompat.enableEdgeToEdge(getWindow());
        setContentView(R.layout.activity_main);

        ViewCompat.setOnApplyWindowInsetsListener(findViewById(R.id.main), (v, insets) -> {
            Insets systemBars = insets.getInsets(WindowInsetsCompat.Type.systemBars());
            v.setPadding(systemBars.left, systemBars.top, systemBars.right, systemBars.bottom);
            return insets;
        });

        config = new BridgeConfig(this);

        initViews();
        setupSwitches();
        setupAuthToken(findViewById(R.id.btn_regen_token));
        setupPermissionsButton();
        setupWarningButtons();

        setMainContentEnabled(false);
        updatePermissionStatus();
        checkEnvironmentAndRefresh(true);
    }

    @Override
    protected void onResume() {
        super.onResume();
        updatePermissionStatus();
    }

    @Override
    public boolean onCreateOptionsMenu(Menu menu) {
        getMenuInflater().inflate(R.menu.main_menu, menu);
        return true;
    }

    @Override
    public boolean onOptionsItemSelected(@NonNull MenuItem item) {
        if (item.getItemId() == R.id.action_refresh) {
            checkEnvironmentAndRefresh(true);
            return true;
        }
        return super.onOptionsItemSelected(item);
    }

    private void initViews() {
        MaterialToolbar toolbar = findViewById(R.id.toolbar);
        setSupportActionBar(toolbar);
        if (getSupportActionBar() != null) {
            getSupportActionBar().setTitle(R.string.app_name);
            getSupportActionBar().setSubtitle("Checking environment...");
        }

        cardRootWarning = findViewById(R.id.card_root_warning);
        cardTermuxWarning = findViewById(R.id.card_termux_warning);
        tvTermuxWarningTitle = findViewById(R.id.tv_termux_warning_title);
        tvTermuxWarningText = findViewById(R.id.tv_termux_warning_text);
        btnLaunchTermux = findViewById(R.id.btn_launch_termux);
        layoutMainContent = findViewById(R.id.layout_main_content);
        layoutLoadingOverlay = findViewById(R.id.layout_loading_overlay);
        tvLoadingStatus = findViewById(R.id.tv_loading_status);

        switchEnabled = findViewById(R.id.switch_enabled);
        switchBoot = findViewById(R.id.switch_boot);
        switchInteractive = findViewById(R.id.switch_interactive);
        tvAuthToken = findViewById(R.id.tv_auth_token);
        tvPermissionsStatus = findViewById(R.id.tv_permissions_status);
        btnRequestPermissions = findViewById(R.id.btn_request_permissions);
    }

    private void setupWarningButtons() {
        findViewById(R.id.btn_exit_app).setOnClickListener(v -> finish());
        findViewById(R.id.btn_retry_root).setOnClickListener(v -> checkEnvironmentAndRefresh(true));
        findViewById(R.id.btn_recheck_termux).setOnClickListener(v -> checkEnvironmentAndRefresh(!rootVerified));
        btnLaunchTermux.setOnClickListener(v -> TermuxManager.launchTermux(MainActivity.this));
    }

    private void checkEnvironmentAndRefresh(boolean checkRootFirst) {
        showLoading(checkRootFirst ? "Checking root & Termux..." : "Checking Termux installation...");

        executor.execute(() -> {
            boolean hasRoot = !checkRootFirst && rootVerified;
            if (checkRootFirst || !rootVerified) {
                hasRoot = RootShell.checkRoot();
            }

            if (!hasRoot) {
                rootVerified = false;
                currentTermuxInfo = null;
                config.setEnvironmentReady(false);
                runOnUiThread(() -> {
                    if (isFinishing() || isDestroyed()) return;
                    hideLoading();
                    setSubtitle("Root: DENIED");
                    cardRootWarning.setVisibility(View.VISIBLE);
                    cardTermuxWarning.setVisibility(View.GONE);
                    setMainContentEnabled(false);
                });
                return;
            }

            rootVerified = true;
            TermuxManager.TermuxInfo termuxInfo = TermuxManager.getTermuxInfo(MainActivity.this);
            currentTermuxInfo = termuxInfo;

            if (!termuxInfo.isInstalled) {
                config.setEnvironmentReady(false);
                runOnUiThread(() -> {
                    if (isFinishing() || isDestroyed()) return;
                    hideLoading();
                    setSubtitle("Root: OK | Termux: NOT INSTALLED");
                    tvTermuxWarningTitle.setText("Termux Required");
                    tvTermuxWarningText.setText(
                            "Termux package (com.termux) was not found on this device in user or system partitions. "
                                    + "Please install and initialize Termux to enable PhoneBridge."
                    );
                    btnLaunchTermux.setVisibility(View.GONE);
                    cardRootWarning.setVisibility(View.GONE);
                    cardTermuxWarning.setVisibility(View.VISIBLE);
                    setMainContentEnabled(false);
                });
                return;
            }

            if (!termuxInfo.isInitialized) {
                config.setEnvironmentReady(false);
                String pathInfo = !termuxInfo.packagePath.isEmpty() ? "\nPath: " + termuxInfo.packagePath : "";
                String sysInfo = termuxInfo.isSystemApp ? " as a System App" : "";
                runOnUiThread(() -> {
                    if (isFinishing() || isDestroyed()) return;
                    hideLoading();
                    setSubtitle("Root: OK | Termux: SETUP REQUIRED");
                    tvTermuxWarningTitle.setText("Termux Setup Required");
                    tvTermuxWarningText.setText(
                            "Termux is installed" + sysInfo + pathInfo
                                    + ", but its command environment (usr/bin) was not found or has not been initialized. "
                                    + "Tap Launch Termux to open it once, then tap Re-check Termux."
                    );
                    btnLaunchTermux.setVisibility(View.VISIBLE);
                    cardRootWarning.setVisibility(View.GONE);
                    cardTermuxWarning.setVisibility(View.VISIBLE);
                    setMainContentEnabled(false);
                });
                return;
            }

            if (termuxInfo.uid <= 0) {
                config.setEnvironmentReady(false);
                runOnUiThread(() -> {
                    if (isFinishing() || isDestroyed()) return;
                    hideLoading();
                    setSubtitle("Root: OK | Termux: UID ERROR");
                    tvTermuxWarningTitle.setText("Termux UID Not Found");
                    tvTermuxWarningText.setText(
                            "Termux is installed, but its Linux UID could not be determined. "
                                    + "Tap Launch Termux once, then tap Re-check Termux."
                    );
                    btnLaunchTermux.setVisibility(View.VISIBLE);
                    cardRootWarning.setVisibility(View.GONE);
                    cardTermuxWarning.setVisibility(View.VISIBLE);
                    setMainContentEnabled(false);
                });
                return;
            }

            config.setEnvironmentReady(true);
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) return;
                hideLoading();
                updateReadySubtitle(termuxInfo);
                cardRootWarning.setVisibility(View.GONE);
                cardTermuxWarning.setVisibility(View.GONE);
                setMainContentEnabled(true);
                updatePermissionStatus();
            });
        });
    }

    private void updateReadySubtitle(TermuxManager.TermuxInfo info) {
        String sysLabel = info.isSystemApp ? " (System)" : "";
        String ipcLabel = config.isEnabled() ? "IPC Ready" : "IPC Disabled";
        setSubtitle("UID: " + info.uid + " (" + info.username + ")" + sysLabel + " | " + ipcLabel);
    }

    private void setSubtitle(String subtitle) {
        if (getSupportActionBar() != null) {
            getSupportActionBar().setSubtitle(subtitle);
        }
    }

    private void showLoading(String message) {
        tvLoadingStatus.setText(message);
        layoutLoadingOverlay.setVisibility(View.VISIBLE);
    }

    private void hideLoading() {
        layoutLoadingOverlay.setVisibility(View.GONE);
    }

    private void setMainContentEnabled(boolean enabled) {
        layoutMainContent.setAlpha(enabled ? 1.0f : 0.4f);
        setViewGroupEnabled(layoutMainContent, enabled);
    }

    private void setViewGroupEnabled(View view, boolean enabled) {
        view.setEnabled(enabled);
        if (view instanceof ViewGroup) {
            ViewGroup group = (ViewGroup) view;
            for (int i = 0; i < group.getChildCount(); i++) {
                setViewGroupEnabled(group.getChildAt(i), enabled);
            }
        }
    }

    private void setupSwitches() {
        switchEnabled.setChecked(config.isEnabled());
        switchEnabled.setOnCheckedChangeListener((buttonView, isChecked) -> {
            config.setEnabled(isChecked);
            if (currentTermuxInfo != null && currentTermuxInfo.isReady()) {
                updateReadySubtitle(currentTermuxInfo);
            }
            Toast.makeText(this, isChecked ? "PhoneBridge Enabled" : "PhoneBridge Disabled", Toast.LENGTH_SHORT).show();
        });

        switchBoot.setChecked(config.isBootEnabled());
        switchBoot.setOnCheckedChangeListener((buttonView, isChecked) -> config.setBootEnabled(isChecked));

        switchInteractive.setChecked(config.isInteractiveSending());
        switchInteractive.setOnCheckedChangeListener((buttonView, isChecked) -> config.setInteractiveSending(isChecked));
    }

    private void setupAuthToken(Button btnRegenToken) {
        tvAuthToken.setText(config.getAuthToken());
        btnRegenToken.setOnClickListener(v -> {
            String newToken = UUID.randomUUID().toString().replace("-", "").substring(0, 16);
            config.setAuthToken(newToken);
            tvAuthToken.setText(newToken);
            Toast.makeText(this, "Auth token regenerated", Toast.LENGTH_SHORT).show();
        });
    }

    private void setupPermissionsButton() {
        btnRequestPermissions.setOnClickListener(v -> {
            List<String> missing = PermissionManager.getMissingPermissions(this);
            if (!missing.isEmpty()) {
                permissionLauncher.launch(missing.toArray(new String[0]));
            } else {
                Toast.makeText(this, "All permissions already granted", Toast.LENGTH_SHORT).show();
            }
        });
    }

    private void updatePermissionStatus() {
        boolean allGranted = PermissionManager.hasAllPermissions(this);
        List<String> missing = PermissionManager.getMissingPermissions(this);
        boolean envReady = currentTermuxInfo != null && currentTermuxInfo.isReady() && rootVerified;

        StringBuilder sb = new StringBuilder();
        if (allGranted) {
            sb.append("✓ Status: ALL REQUIRED PERMISSIONS GRANTED\n\n");
            for (String perm : PermissionManager.REQUIRED_PERMISSIONS) {
                sb.append("• ").append(getShortPermName(perm)).append(": GRANTED\n");
            }
            btnRequestPermissions.setEnabled(false);
            btnRequestPermissions.setText("All Granted");
        } else {
            sb.append("✗ Status: MISSING ").append(missing.size()).append(" PERMISSION(S)\n\n");
            for (String perm : PermissionManager.REQUIRED_PERMISSIONS) {
                boolean granted = checkSelfPermission(perm) == PackageManager.PERMISSION_GRANTED;
                sb.append("• ").append(getShortPermName(perm))
                        .append(": ").append(granted ? "GRANTED" : "MISSING").append("\n");
            }
            btnRequestPermissions.setEnabled(envReady);
            btnRequestPermissions.setText("Request Missing Permissions");
        }

        tvPermissionsStatus.setText(sb.toString().trim());
    }

    private String getShortPermName(String permission) {
        int lastIndex = permission.lastIndexOf('.');
        return lastIndex != -1 ? permission.substring(lastIndex + 1) : permission;
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        executor.shutdown();
    }
}
