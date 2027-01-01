package app.vocalpitch.detector

import androidx.compose.ui.res.stringResource
import android.content.Context
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.revenuecat.purchases.PurchaseParams
import com.revenuecat.purchases.PurchasesException
import com.revenuecat.purchases.PurchasesTransactionException
import com.revenuecat.purchases.awaitPurchase
import org.json.JSONObject
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import com.revenuecat.purchases.CustomerInfo
import com.revenuecat.purchases.Offering
import com.revenuecat.purchases.ProductType
import com.revenuecat.purchases.Purchases
import com.revenuecat.purchases.PurchasesConfiguration
import com.revenuecat.purchases.awaitCustomerInfo
import com.revenuecat.purchases.awaitOfferings
import com.revenuecat.purchases.awaitRestore
import com.revenuecat.purchases.models.StoreTransaction
import com.revenuecat.purchases.ui.revenuecatui.PaywallDialog
import com.revenuecat.purchases.ui.revenuecatui.PaywallDialogOptions
import com.revenuecat.purchases.ui.revenuecatui.PaywallListener
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

internal fun configurePurchases(context: Context) {
    val key = BuildConfig.REVENUECAT_KEY
    if (Purchases.isConfigured) return
    if (key.startsWith("goog_") || (BuildConfig.DEBUG && key.startsWith("test_"))) {
        Purchases.configure(PurchasesConfiguration.Builder(context, key).build())
    }
}

private val CustomerInfo.hasPro: Boolean get() = entitlements["pro"]?.isActive == true

internal const val FREE_LIMIT = 3

// Deleting a recent take must not unarchive an older one.
internal fun archivedTakeIds(sorted: List<SavedTake>, previous: Set<String>): Set<String> =
    previous + sorted.drop(FREE_LIMIT).map { it.id }

internal class LifetimeAccess(private val scope: CoroutineScope) {
    val configured get() = Purchases.isConfigured
    var unlocked by mutableStateOf(false)
        private set
    var busy by mutableStateOf(false)
        private set
    var plan by mutableStateOf<Offering?>(null)
        private set
    var message by mutableStateOf<Int?>(null)
    private var pending: (() -> Unit)? = null

    suspend fun refresh() {
        if (!configured || busy) return
        try {
            val info = Purchases.sharedInstance.awaitCustomerInfo()
            if (!busy && plan == null) unlocked = info.hasPro
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: com.revenuecat.purchases.PurchasesException) {
            // Keep the last known state. A user-initiated request can retry.
        }
    }

    fun dismiss() {
        pending = null
        plan = null
    }

    fun complete(info: CustomerInfo) {
        unlocked = info.hasPro
        val action = pending
        dismiss()
        if (unlocked) action?.invoke() else message = R.string.purchase_inactive
    }

    fun restore() = perform(true, { true }) {}

    fun request(allowed: () -> Boolean, action: () -> Unit = {}) {
        if (!allowed()) return
        if (unlocked) action() else perform(false, allowed, action)
    }

    private fun perform(restore: Boolean, allowed: () -> Boolean, action: () -> Unit) {
        if (busy || plan != null) return
        if (!configured) {
            message = R.string.purchase_disabled
            return
        }
        busy = true
        scope.launch {
            try {
                val sdk = Purchases.sharedInstance
                if (restore) {
                    complete(sdk.awaitRestore())
                    if (unlocked) message = R.string.purchase_restored
                } else if (sdk.awaitCustomerInfo().hasPro) {
                    unlocked = true
                    if (allowed()) action()
                } else {
                    val current = sdk.awaitOfferings().current
                    if (!allowed()) return@launch
                    if (current == null || current.availablePackages.size != 1 ||
                        current.lifetime?.product?.type != ProductType.INAPP) {
                        message = R.string.purchase_unavailable
                        return@launch
                    }
                    pending = { if (allowed()) action() }
                    plan = current
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                if (allowed()) message = if (restore) R.string.purchase_restore_error
                    else R.string.purchase_error
            } finally {
                busy = false
            }
        }
    }
}

@Composable
internal fun PurchaseDialogs(access: LifetimeAccess) {
    access.message?.let { text ->
        AlertDialog(
            onDismissRequest = { access.message = null },
            title = { Text(stringResource(R.string.purchase_title)) },
            text = { Text(stringResource(text)) },
            confirmButton = { TextButton(onClick = { access.message = null }) { Text(stringResource(R.string.purchase_ok)) } },
        )
    }
    access.plan?.let { plan ->
        val context = LocalContext.current
        val language = LocalConfiguration.current.locales[0].language
        val translation = remember(language) {
            context.assets.open("Lifetime.json").bufferedReader().use {
                JSONObject(it.readText()).optJSONObject(language)
            }
        }
        if (translation != null && plan.lifetime != null) {
            CompositionLocalProvider(LocalLayoutDirection provides
                if (language == "ur") LayoutDirection.Rtl else LayoutDirection.Ltr) {
                LocalLifetimeDialog(access, translation, requireNotNull(plan.lifetime))
            }
            return
        }
        val options = remember(plan) {
            PaywallDialogOptions.Builder()
                .setOffering(plan)
                .setShouldDisplayDismissButton(true)
                .setDismissRequest(access::dismiss)
                .setListener(object : PaywallListener {
                    override fun onPurchaseCompleted(customerInfo: CustomerInfo, storeTransaction: StoreTransaction) {
                        access.complete(customerInfo)
                    }

                    override fun onRestoreCompleted(customerInfo: CustomerInfo) {
                        access.complete(customerInfo)
                    }
                })
                .build()
        }
        PaywallDialog(options)
    }
}

// For languages outside the hosted editor, keep the same RevenueCat package and entitlement.
@Composable
private fun LocalLifetimeDialog(access: LifetimeAccess, copy: JSONObject, item: com.revenuecat.purchases.Package) {
    val activity = LocalContext.current as android.app.Activity
    val links = LocalUriHandler.current
    val scope = rememberCoroutineScope()
    val accent = Color(0xFF6ED4E8)
    var working by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }

    fun submit(restore: Boolean) {
        if (working) return
        working = true
        failed = false
        scope.launch {
            try {
                val sdk = Purchases.sharedInstance
                val info = if (restore) sdk.awaitRestore() else {
                    sdk.awaitPurchase(PurchaseParams.Builder(activity, item).build()).customerInfo
                }
                if (info.hasPro) access.complete(info) else failed = true
            } catch (e: CancellationException) {
                throw e
            } catch (e: PurchasesTransactionException) {
                failed = !e.userCancelled
            } catch (_: PurchasesException) {
                failed = true
            } finally {
                working = false
            }
        }
    }

    androidx.compose.ui.window.Dialog(onDismissRequest = { if (!working) access.dismiss() }) {
        Surface(shape = MaterialTheme.shapes.extraLarge, color = Color(0xFF0B0C0F), contentColor = Color.White) {
            Column(Modifier.verticalScroll(rememberScrollState()).padding(24.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                Text(stringResource(R.string.app_name), color = accent)
                Text(copy.getString("name"), style = MaterialTheme.typography.headlineMedium)
                Text(copy.getString("description"))
                if (failed) Text(copy.getString("error"), color = Color(0xFFFFAD85))
                Button(
                    onClick = { submit(false) }, enabled = !working, modifier = Modifier.fillMaxWidth(),
                    colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = Color.Black),
                ) { Text(copy.getString("buy") + " · " + item.product.price.formatted) }
                Text(copy.getString("billing"), style = MaterialTheme.typography.bodySmall)
                if (working) LinearProgressIndicator(color = accent)
                TextButton(enabled = !working, onClick = { submit(true) }) { Text(copy.getString("restore"), color = accent) }
                Row {
                    for (page in listOf("terms", "privacy")) {
                        TextButton(onClick = { links.openUri("https://vocalpitchdetector.vocalfit.app/en/$page") }) {
                            Text(copy.getString(page), color = Color.White)
                        }
                    }
                }
                TextButton(enabled = !working, onClick = access::dismiss) { Text(copy.getString("close"), color = accent) }
            }
        }
    }
}
